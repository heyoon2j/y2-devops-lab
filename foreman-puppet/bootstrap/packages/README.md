# 다운로드한 설치 패키지

```text
packages/
├── agent/        # 대상 OS·CPU별 Agent RPM/DEB·의존성·SHA256SUMS
├── rpm/          # 제품·Java·의존성 RPM + repodata/
├── keys/         # 패키지 검증용 GPG 공개키
└── manifests/    # 버전·출처·공개키 지문·SHA256 기록
```

README 외의 실제 반입 파일은 Git에서 제외된다. 설치 입력은 이 폴더가 아니라 `bootstrap/config/server.json`에 작성한다.
`bootstrap/config/server.json`에 실제 주소·버전·키 정보를 직접 채운다. 기존 입력을 덮어쓰지 않는다.
상대 경로는 bootstrap 기준으로 `packages/rpm`, `packages/keys/foreman.asc`, `packages/keys/openvox.asc`를 사용한다.
프로젝트 전체를 서버로 반입하며 Git clone만으로 RPM/키/실제 입력이 따라오지는 않는다.
개인키·PAT·비밀번호는 공통 번들에 넣지 않는다. [설치 시작 안내](../README.md)를 따른다.

## 기존 local 폴더를 사용했다면

기존 server.json은 `config/server.json`으로, rpm-repo 내용은 `packages/rpm/`으로, keys·manifests 내용은 각각 같은 이름의 packages 하위 폴더로 옮긴다.
목적지에 파일이 있으면 덮어쓰지 말고 먼저 비교한다. 입력의 local_path·repository_key_files도 새 경로로 수정한다.
기존 해시 목록이 rpm-repo/·keys/를 기준으로 작성됐다면 경로가 달라지므로 기존 기록을 보존하고 새 배치에서 해시 목록을 다시 만든다.
이미 로컬 repo를 등록한 서버는 새 경로에서 repo.sh를 다시 적용해야 한다. 스크립트가 기존 반입 파일을 자동 이동하거나 입력을 덮어쓰지는 않는다.
