"""Local 1:1 YuNet/SFace verification. Pose challenges are basic replay resistance,
not certified presentation-attack detection or a guarantee against spoofing.
"""
import base64
import hashlib
from io import BytesIO
import json
import math
import os
from pathlib import Path
from threading import Lock

from cryptography.fernet import Fernet, InvalidToken
from fastapi import HTTPException
from PIL import Image, ImageOps

ROOT = Path(__file__).resolve().parents[1]
MODEL_ID = 'opencv-sface-2021dec-yunet-2023mar-v1'
_lock = Lock()
_models = None


def vault():
    path = Path(os.getenv('HRM_BIOMETRIC_KEY_FILE', str(ROOT / '.runtime/biometric.key')))
    try:
        return Fernet(path.read_bytes().strip())
    except (OSError, ValueError):
        raise HTTPException(503, 'Chưa cấu hình khóa bảo vệ khuôn mặt. Vui lòng liên hệ quản trị viên.') from None


def encrypt(data):
    return vault().encrypt(data)


def decrypt(data):
    try:
        return vault().decrypt(bytes(data))
    except InvalidToken:
        raise HTTPException(503, 'Không đọc được dữ liệu khuôn mặt. Vui lòng kiểm tra khóa bảo vệ.') from None


def _load():
    global _models
    if _models is None:
        import cv2
        folder = Path(os.getenv('HRM_FACE_MODELS_DIR', str(ROOT / '.runtime/face-models')))
        try:
            detector = cv2.FaceDetectorYN.create(str(folder / 'face_detection_yunet_2023mar.onnx'), '', (320, 320), 0.9)
            recognizer = cv2.FaceRecognizerSF.create(str(folder / 'face_recognition_sface_2021dec.onnx'), '')
        except cv2.error:
            raise HTTPException(503, 'Chưa có mô hình nhận diện khuôn mặt trên máy chủ.') from None
        _models = (detector, recognizer)
    return _models


def inspect_image(encoded):
    import cv2
    import numpy as np
    try:
        raw = base64.b64decode(encoded, validate=True)
        if not 1000 <= len(raw) <= 3 * 1024 * 1024:
            raise ValueError()
        with Image.open(BytesIO(raw)) as source:
            if source.width * source.height > 12_000_000 or source.format not in ('JPEG','PNG','WEBP'):
                raise ValueError()
            picture = ImageOps.exif_transpose(source).convert('RGB')
            picture.thumbnail((1280,1280))
        image = cv2.cvtColor(np.array(picture), cv2.COLOR_RGB2BGR)
    except (ValueError, OSError, Image.DecompressionBombError):
        raise HTTPException(422, 'Ảnh camera không hợp lệ hoặc quá lớn. Hãy chụp lại.') from None
    with _lock:
        detector, recognizer = _load()
        detector.setInputSize((image.shape[1],image.shape[0]))
        _, faces = detector.detect(image)
        if faces is None or len(faces) != 1:
            raise HTTPException(422, 'Ảnh phải có đúng một khuôn mặt, đủ sáng và không bị che.')
        face = faces[0]
        if min(face[2],face[3]) < 100:
            raise HTTPException(422, 'Khuôn mặt quá xa. Hãy đưa điện thoại lại gần.')
        aligned = recognizer.alignCrop(image, face)
        if cv2.Laplacian(cv2.cvtColor(aligned,cv2.COLOR_BGR2GRAY),cv2.CV_64F).var() < 35:
            raise HTTPException(422, 'Ảnh khuôn mặt bị mờ. Hãy giữ yên và chụp lại.')
        vector = recognizer.feature(aligned).flatten().copy()
        norm = np.linalg.norm(vector)
        if not np.isfinite(norm) or norm <= 0:
            raise HTTPException(422, 'Chưa trích xuất được khuôn mặt. Hãy chụp lại.')
        vector /= norm
    # Nose displacement relative to the eye midpoint, invariant to image scale.
    eyes = sorted([(float(face[4]),float(face[5])),(float(face[6]),float(face[7]))])
    yaw = (float(face[8]) - (eyes[0][0] + eyes[1][0])/2) / max(1,eyes[1][0]-eyes[0][0])
    preview = BytesIO()
    picture.thumbnail((640,640))
    picture.save(preview,'JPEG',quality=85)
    return {'vector':vector.tolist(), 'yaw':yaw,
            'hash': hashlib.sha256(image.tobytes()).hexdigest(), 'portrait':preview.getvalue()}


def cosine(a,b):
    import numpy as np
    aa,bb = np.asarray(a,dtype=float),np.asarray(b,dtype=float)
    norm = np.linalg.norm(aa)*np.linalg.norm(bb)
    if aa.ndim != 1 or aa.shape != bb.shape or not np.isfinite(norm) or norm <= 0:
        raise HTTPException(503, 'Hồ sơ khuôn mặt không hợp lệ. Cần đăng ký và xác minh lại.')
    score = float(np.dot(aa,bb) / norm)
    if not math.isfinite(score):
        raise HTTPException(503, 'Không đối chiếu được hồ sơ khuôn mặt.')
    return score


def verify_sequence(images, poses, template=None):
    inspected = [inspect_image(image) for image in images]
    if len({image['hash'] for image in inspected}) != 3:
        raise HTTPException(422, 'Cần chụp ba ảnh trực tiếp khác nhau theo hướng dẫn.')
    center = inspected[0]['yaw']
    if abs(center) > 0.25:
        raise HTTPException(422, 'Ảnh đầu tiên cần nhìn thẳng vào camera.')
    turn = inspected[1]['yaw'] - center
    last = inspected[2]['yaw'] - center
    if abs(turn) < 0.10 or (poses[2] == 'opposite' and (last * turn >= 0 or abs(last) < 0.10)) or (poses[2] == 'front' and abs(last) > 0.12):
        raise HTTPException(422, 'Chưa xác nhận được động tác quay mặt. Hãy làm lại theo hướng dẫn.')
    if min(cosine(inspected[0]['vector'],i['vector']) for i in inspected[1:]) < 0.363:
        raise HTTPException(422, 'Các ảnh không khớp cùng một người. Hãy chụp lại.')
    score = None
    if template is not None:
        score = max(cosine(inspected[0]['vector'],v) for v in template)
        try:
            threshold = float(os.getenv('HRM_FACE_MATCH_THRESHOLD','0.45'))
            if not 0.363 <= threshold <= 1:
                raise ValueError()
        except ValueError:
            raise HTTPException(503, 'Cấu hình ngưỡng nhận diện không hợp lệ.') from None
        if score < threshold:
            raise HTTPException(403, 'Khuôn mặt chưa khớp hồ sơ đã được duyệt. Hãy thử lại hoặc liên hệ quản lý.')
    return {'vectors':[i['vector'] for i in inspected], 'portrait':inspected[0]['portrait'],
            'hashes':[i['hash'] for i in inspected], 'score':score}
