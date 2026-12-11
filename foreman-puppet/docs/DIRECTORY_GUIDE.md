# 디렉터리 안내

이 프로젝트는 **처음 설치하는 파일**, **설치 후 계속 적용할 코드**, **설명 문서**로 나누어 보면 된다.
아래 경로는 저장소 기준이다. 설치된 서버의 `/etc/puppetlabs/` 같은 실행 경로와는 다르다.

## 전체 구조

```text
foreman-puppet/
├── README.md                       # 시작 페이지
├── bootstrap/                      # ① 관리 서버·Agent 최초 설치와 등록
│   ├── README.md                   # 입력 작성과 실행 순서
│   ├── REFERENCE.md                # 필요할 때 보는 설치 상세 조건
│   ├── examples/
│   │   ├── server-rocky9.json      # Rocky 9 x86_64 관리 서버 입력 예제 → 복사해서 수정
│   │   ├── server.json             # 이전 Ubuntu 관리 서버 예제
│   │   ├── agent.json              # 대상 Agent 입력 예제
│   │   └── register.sh             # user-data 등록 함수 호출 예제
│   ├── server/                     # repo.sh(로컬 RPM 연결) → install → CA → config
│   ├── packages/                   # README 외에는 Git 제외. 실제 반입 파일
│   │   ├── rpm/               # 관리 서버 RPM·의존성 + repodata
│   │   ├── keys/                   # GPG 공개키
│   │   └── manifests/              # 버전·출처·해시 기록
│   ├── agent/                      # 대상 Agent의 repo·install·config 스크립트
│   ├── user-data/                  # Foreman API 등록 함수: Shell·Go
│   ├── config/                     # 실행기가 읽는 설정 원본
│   │   ├── server.json             # 실제 설치 입력 — Git 제외
│   │   ├── packages/
│   │   │   ├── foreman-rpm.json    # Rocky용 Foreman·Proxy·플러그인·DB 목록
│   │   │   ├── foreman.json        # Ubuntu용 목록
│   │   │   ├── openvox-server.json # OpenVox Server와 Agent 목록
│   │   │   └── openvox-agent.json  # 대상 Agent 목록
│   │   ├── versions.json          # 선택한 제품 버전 기준
│   │   ├── repos/apt/             # Agent/이전 입력용 APT 저장소 템플릿
│   │   ├── repos/yum/             # Agent/이전 입력용 RPM 저장소 템플릿
│   │   ├── server/                # Foreman·OpenVox installer 설정 템플릿
│   │   └── agent/                 # puppet.conf 템플릿
│   └── lib/                        # 스크립트가 함께 사용하는 구현
│
├── manifests/site.pp               # ② Puppet 환경의 시작점. 실제 Role은 Foreman ENC가 배정
├── environment.conf                # Puppet 환경의 모듈 경로
├── hiera.yaml                      # CSP·환경별 설정값 조회 순서
├── data/                           # 지속 관리할 설정값
│   ├── common.yaml                 # 공통 기본값
│   ├── csp/                        # aws·gcp·kc별 값
│   └── deploy_env/                 # dev·prd별 값
├── site-modules/                   # 설정을 실제로 적용하는 Puppet 코드
│   ├── role/manifests/             # 서버별 기능 묶음: base·devops·data_infra·unmanaged 등
│   └── profile/
│       ├── manifests/             # 패키지·SSH·서비스 등 기능 구현
│       ├── templates/             # 대상 서버 설정 파일을 만드는 EPP 템플릿
│       └── files/                 # 배포 파일·검증 도구
│
├── docs/                           # ③ 설명과 절차
│   ├── README.md                   # 필요한 문서를 고르는 목차
│   ├── DIRECTORY_GUIDE.md          # 지금 읽는 문서
│   ├── architecture/              # 구성 요소·관계·인증서·이중화 설계
│   ├── installation/              # 패키지 반입·NLB·설치·등록 절차
│   ├── policy/                    # Role·관리 제외·서비스 정책
│   └── operations/                # README.md에서 운영·변경·백업·업데이트 시작
├── server/dev.example.yaml         # 서버·NLB·DB 계획값. 실행기가 자동으로 읽지 않음
├── scripts/                        # 플랫폼 정보 수집·설치 전 점검
├── tests/                          # Catalog·설치 계획·등록·SSH·서비스 검증
└── Gemfile / Gemfile.lock           # 검증용 Ruby 의존성
```

일부 파일을 생략한 지도다. 폴더 자체를 바꾸거나 생성하라는 뜻은 아니다.

서버에 반입할 실제 배치 경로는 [설치 안내의 파일 배치](../bootstrap/README.md#2-서버에-올릴-파일)를 따른다. 이 지도는 저장소 구조이며 서버 파일 복사 경로가 아니다.

## 내가 수정할 파일은 어디인가

| 하려는 일 | 먼저 볼 곳 |
| --- | --- |
| 지금 Rocky 서버 설치 | `bootstrap/examples/server-rocky9.json`을 복사한 실제 입력 파일 |
| 설치할 패키지명 확인 | [설치 패키지 표](../bootstrap/README.md#설치할-패키지) |
| 설치할 패키지 추가 | `bootstrap/config/packages/`의 해당 목록 + 입력의 정확한 버전 |
| 설치된 관리 서버의 설정 변경 | `bootstrap/config/server/` 템플릿 |
| Agent가 접속할 Puppet/CA 주소 변경 | Agent 입력 파일과 `bootstrap/config/agent/puppet.conf.tmpl` |
| 노드의 Role·팀·환경 변경 | Foreman Hostgroup/호스트 정책. 로컬 Fact로 덮어쓰지 않음 |
| 관리할 SSH·패키지·서비스 값 변경 | `data/` |
| 새로운 관리 기능 추가 | `site-modules/profile/` 구현 후 필요한 Role에서 선택 |
| NLB 설정 확인 | [NLB 설정 문서](installation/NLB_CONFIGURATION.md) |

평소 서버별 입력을 넣을 때는 `bootstrap/server/*.sh`나 `bootstrap/lib/`를 수정하지 않는다.
그 파일은 실행 로직이며, 입력은 `--config`로 읽는다.

## 파일이 사용되는 흐름

```text
최초 설치
bootstrap/packages/rpm + keys → server/repo.sh → DNF 로컬 저장소
bootstrap/config/server.json + config/ → server/*.sh → 관리 서버 설치·설정

지속 관리
Foreman의 Role 배정 → 해당 Role이 Profile 선택
                  → Hiera가 data/의 값을 조회 → Catalog 생성
                  → Agent가 받아 대상 서버에 적용·결과 보고
```

처음 구축할 때는 [설치 시작 안내](../bootstrap/README.md), 설치 후에는 [운영·관리 안내](operations/README.md)를 보면 된다.

현재 관리 서버는 packages의 다운로드 RPM을 사용한다. server/foreman-repo.sh·openvox-repo.sh도 server/repo.sh로 연결되며 config/repos 템플릿은 사용하지 않는다. server의 설치·CA·설정 명령은 config/server.json을 기본으로 읽는다.
