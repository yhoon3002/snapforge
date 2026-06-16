# Snapforge — ML 자산/실험

배포 런타임 코드가 아니라 학습·프롬프트·평가용. (런타임 변환/검출은 apps/backend 안에 있음)
- `prompts/`    VLM 속성 추출 프롬프트 템플릿
- `training/`   스타일 LoRA·화면검출 분류기 학습
- `eval/`       룰북/디덥 품질 평가셋·메트릭
- `inference/`  (선택) GPU 추론 서비스 (Modal/RunPod 배포)
- `models/`     학습 가중치/LoRA — Git LFS/DVC, 본문 커밋 제외
