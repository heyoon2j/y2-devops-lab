# 실제 반입 파일 위치

이 폴더는 설치 서버에 복사할 파일을 모으는 곳이다. README 외의 파일은 Git에서 제외된다.

```text
local/
├── server.json      # ../examples/server-rocky9.json을 복사한 실제 입력
├── rpm-repo/        # 관리 서버용 제품·Java·의존성 RPM + repodata/
├── keys/            # 검증한 GPG 공개키 (서비스 인증서/개인키가 아님)
└── manifests/       # 전체 버전·출처·서명·해시 기록
```

프로젝트 루트에서 다음을 실행해 폴더·입력을 준비한다.

```sh
mkdir -p bootstrap/local/rpm-repo bootstrap/local/keys bootstrap/local/manifests
cp -i bootstrap/examples/server-rocky9.json bootstrap/local/server.json
chmod 600 bootstrap/local/server.json
```

실제 JSON 값을 채우고 파일을 복사한 뒤 `bash bootstrap/server/repo.sh`로 계획을 확인한다.
이후 server의 install·ca-init·configure 명령도 이 server.json을 기본으로 읽는다.
관리 서버 설치는 반입 RPM 방식이며 config/repos의 외부 저장소 템플릿은 사용하지 않는다.
기존 `server.json`이 있으면 예제로 덮어쓰지 않는다. RPM/키 파일명은 그대로 두고 입력의 경로를 맞춘다.
프로젝트를 설치 서버로 옮긴 뒤에도 같은 bootstrap 아래 구조를 유지한다.
개인키·PAT·비밀번호는 공통 번들에 넣지 않고 별도 보안 경로로 관리한다.
전체 순서는 [설치 시작 안내](../README.md)를 따른다.
