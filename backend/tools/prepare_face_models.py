"""Download pinned OpenCV models, verify SHA256, and prepare a private vault key."""
import hashlib
import os
from pathlib import Path
import sys
from urllib.request import urlopen
from cryptography.fernet import Fernet
from dotenv import load_dotenv

ROOT = Path(__file__).resolve().parents[1]
load_dotenv(ROOT / '.env')
MODELS = {
    'face_detection_yunet_2023mar.onnx': ('face_detection_yunet', '8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4'),
    'face_recognition_sface_2021dec.onnx': ('face_recognition_sface', '0ba9fbfa01b5270c96627c4ef784da859931e02f04419c829e83484087c34e79'),
}


def prepare():
    folder = Path(os.getenv('HRM_FACE_MODELS_DIR',str(ROOT / '.runtime/face-models')))
    folder.mkdir(parents=True, exist_ok=True)
    for filename, (model, expected) in MODELS.items():
        target = folder / filename
        if target.exists() and hashlib.sha256(target.read_bytes()).hexdigest() == expected:
            continue
        url = 'https://media.githubusercontent.com/media/opencv/opencv_zoo/main/models/' + model + '/' + filename
        with urlopen(url, timeout=120) as response:
            data = response.read(45 * 1024 * 1024)
        if hashlib.sha256(data).hexdigest() != expected:
            raise RuntimeError('Face model checksum mismatch: ' + filename)
        target.write_bytes(data)
        print('Verified model:', filename)
    key_file = Path(os.getenv('HRM_BIOMETRIC_KEY_FILE', str(ROOT / '.runtime/biometric.key')))
    key_file.parent.mkdir(parents=True, exist_ok=True)
    try:
        with key_file.open('xb') as output:
            output.write(Fernet.generate_key())
    except FileExistsError:
        pass
    Fernet(key_file.read_bytes().strip())
    print('Biometric encryption key is ready; its value was not displayed.')


if __name__ == '__main__':
    prepare()
