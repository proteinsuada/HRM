# Local face models

Models are obtained from [OpenCV Zoo](https://github.com/opencv/opencv_zoo),
downloaded by `tools/prepare_face_models.py` into ignored private runtime data.
Model binaries are not embedded in the Flutter application or committed here.

| File | License | SHA256 |
|---|---|---|
| face_detection_yunet_2023mar.onnx | MIT; see YuNet-LICENSE.txt | 8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4 |
| face_recognition_sface_2021dec.onnx | Apache 2.0; see SFace-LICENSE.txt | 0ba9fbfa01b5270c96627c4ef784da859931e02f04419c829e83484087c34e79 |

The model files are used without modification. Detector/recognizer integration
and pose checks are HRM application code, not an OpenCV-certified liveness/PAD
solution. Preserve the license notices when distributing the backend/models.
