# POE2 시세 판독기 (Windows 설치형)

게임에서 Ctrl+C 한 아이템의 poe.ninja 평균 시세와 카카오 거래소 매물을 보여 주는 개인용 도구입니다.

- 처음 설치: `setup/POE2_setup_v10.exe` 를 받아 실행 (서명 없는 개인용 설치 파일이라 Windows 경고 → [추가 정보] → [실행])
- 이후 업데이트: 대시보드 맨 위 알림의 [업데이트] 버튼 (이 저장소의 `manifest.json` 과 `app/` 파일을 받아 SHA-256 검사 후 교체)

배포 방법(관리자): `app/` 파일을 바꾸고 `manifest.json` 의 version(업데이트 비교용 정수 vNN, 매번 1씩 올림, server.ps1의 $appBuild와 같게)·label(화면 표시 버전, 예: v0.6)·sha256·size 를 갱신해 올리면 설치한 사람 모두에게 알림이 뜹니다.
