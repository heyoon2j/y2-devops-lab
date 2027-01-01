# 다운로드한 설치 패키지

```text
bootstrap/
├── config/keys/     # GPG 공개키·승인 주 지문 (패키지와 분리)
└── packages/
    ├── agent/      # OS·버전·CPU별 Agent RPM/DEB·의존성·SHA256SUMS
    ├── rpm/        # 관리 서버·Java·의존성 RPM + repodata/
    └── manifests/  # 버전·출처·날짜·반입 검증 기록
```

실제 패키지는 Git에서 제외된다. server.json/플랫폼별 Agent JSON에는 환경·신원·패키지 버전을 입력하고 파일 경로는 반복 입력하지 않는다.
관리 서버는 packages/rpm/, Agent는 packages/agent/<OS>-<버전>-<아키텍처>/를 자동 선택한다. 공개키는 config/keys/, 승인 Agent manifest 해시는 config/agent/<플랫폼>.manifest.sha256에 둔다.
공개키·패키지·검증 기록은 Git clone만으로 준비되지 않는다. 개인키·PAT·비밀번호를 넣지 않는다. [설치 시작 안내](../README.md)를 따른다.

## 기존 local 폴더를 사용했다면

기존 server.json은 config/server/server_active.json으로, rpm-repo 내용은 packages/rpm/으로 옮긴다. 공개키는 config/keys/, 일반 반입 기록은 packages/manifests/로 옮긴다.
이전 packages/keys에 키를 넣었다면 config/keys로 옮기되 같은 이름의 파일은 먼저 비교하고 덮어쓰지 않는다. 실제 반입 파일을 스크립트가 자동 이동하거나 삭제하지 않는다.
기존 JSON의 명시적 local_path·repository_key_files·repository_keys·packages는 호환용으로 지원한다. 새 기본 배치로 전환하려면 승인 지문·해시 기록을 먼저 준비하고 중복 속성을 제거한다.
기존 해시 목록에 경로가 있다면 기존 기록을 보존하고 새 배치에 맞춰 다시 승인한다. 이미 로컬 repo를 등록했다면 새 경로에서 repo.sh의 계획을 확인한 뒤 적용한다.
