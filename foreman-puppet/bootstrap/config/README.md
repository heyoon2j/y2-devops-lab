# 설치 설정 디렉터리

```text
config/
├── README.md                      # 이 안내
├── versions.json                  # 서버·Agent 공통 제품 버전 기준
├── keys/                          # 공통 GPG 공개키·승인 주 지문
├── server/                        # 관리 서버 설치 설정
│   ├── server.json                # 관리 서버의 실제 설치 입력
│   └── package-lists/             # 설치할 패키지 이름 목록
└── agent/                         # 관리 대상 노드 설정
    ├── <OS>-<버전>-<CPU>.json      # 해당 플랫폼의 설치 입력 16개
    └── <플랫폼>.manifest.sha256   # 승인한 번들 해시 (반입 시 작성)
```

별도 .tmpl은 사용하지 않는다. JSON 값과 실행기의 기본 정책으로 실제 서비스 설정을 생성한다. 관리 서버는 server/server.json을 기본으로 읽는다. Agent는 install.sh와 config.sh 양쪽에 같은 플랫폼 JSON을 --config로 지정한다.
Ubuntu20 파일은 준비용이며 설치기 지원을 추가한 것이 아니다. 공통 키·패키지 위치와 버전 예외도 그대로 유지한다.
중복된 루트 agent.json은 제거했다. 각 대상 노드의 certname은 고유하게 입력한다. 패키지 본체는 이 디렉터리가 아닌 bootstrap/packages/에 둔다.

## 기존 입력을 보관하고 있다면

기존 config/server.json의 사용자 수정본은 백업한 뒤 config/server/server.json으로 옮긴다. 새 파일로 덮어쓰기 전에 환경별 값을 비교한다.
기존 config/agent.json 수정본은 해당 플랫폼의 노드별 입력으로 보관하고 --config로 직접 지정하거나 플랫폼 파일 사본에 이관한다. 다른 노드에 같은 certname을 배포하지 않는다.
설치기는 기존 private 입력 경로도 --config로 지정하면 읽지만, 이전 기본 경로를 자동 탐색하거나 기존 파일을 이동하지 않는다.

속성 설명·입력 예시·검증값 준비는 [설치 상세](../REFERENCE.md), 실제 실행 순서는 [설치 시작](../README.md)을 따른다.
