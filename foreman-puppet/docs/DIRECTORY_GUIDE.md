# 전체 디렉터리 안내

이 프로젝트는 **처음 설치**, **설치 후 설정 유지**, **문서**, **검증**으로 나눈다.
지금 설치를 위해 직접 수정하는 파일은 `bootstrap/config/server.json`이고, 받은 관리 서버 RPM은 `bootstrap/packages/rpm/`에 넣는다.

## 전체 구조

```text
foreman-puppet/
├── README.md                         # 시작 페이지
├── bootstrap/                        # ① Foreman·OpenVox·Agent 최초 설치
│   ├── README.md                     # 설치 순서: 여기서 시작
│   ├── REFERENCE.md                  # Agent 반입 설치·입력·Java 상세
│   ├── server/                       # 관리 서버에서 실행
│   │   ├── repo.sh                   # 반입 RPM 검증 → file:// 로컬 저장소
│   │   ├── openvox-install.sh        # OpenVox Server·Agent 설치
│   │   ├── foreman-install.sh        # Foreman·Proxy·플러그인·DB 설치
│   │   ├── ca-init.sh                # 최초 내장 CA 구성
│   │   └── configure.sh              # Foreman·OpenVox·Proxy 설정 적용
│   ├── agent/                        # 관리 대상 서버에서 실행
│   │   ├── install.sh                # 반입 RPM/DEB·의존성만 설치
│   │   └── config.sh                 # puppet.conf 작성·인증서 등록 안내
│   ├── config/                       # 설정값·설정 원본
│   │   ├── server.json               # ★ 관리 서버 주소·RPM 버전 입력
│   │   ├── keys/                     # ★ GPG 공개키와 승인 주 지문
│   │   ├── agent.json                # 기존 기본 입력: Ubuntu 24.04 x86_64
│   │   ├── versions.json             # 선택한 제품 버전 기준
│   │   ├── package-lists/            # 설치할 패키지의 이름 목록 (실제 RPM 아님)
│   │   │   ├── foreman.json          # Foreman·Proxy·플러그인·PostgreSQL
│   │   │   └── openvox-server.json   # OpenVox Server·Agent
│   │   ├── server/                   # installer answers YAML 템플릿
│   │   └── agent/                    # 플랫폼별 Agent 입력과 설정 템플릿
│   │       ├── {OS}-{버전}-{CPU}.json # ★ --config로 선택할 16개 플랫폼 입력
│   │       ├── <플랫폼>.manifest.sha256 # ★ 승인 번들 해시 (반입 시 작성)
│   │       └── puppet.conf.tmpl      # puppet.conf 생성 템플릿
│   ├── packages/                     # ★ 다운로드한 실제 설치 재료 (README 외 Git 제외)
│   │   ├── rpm/                      # Rocky 9 x86_64 관리 서버 RPM·의존성·repodata
│   │   ├── agent/                    # OS·CPU별 Agent RPM/DEB·의존성·SHA256SUMS
│   │   └── manifests/                # 버전·출처·날짜·지문·해시 기록
│   ├── user-data/                    # 서버 생성 시 Foreman API 최초 등록
│   │   ├── register.sh               # 기존 user-data에서 호출할 Shell 함수
│   │   ├── register-call.sh          # 함수 호출·입력 방식
│   │   ├── registration.yaml         # cloud-init 통합 안내
│   │   └── go/                       # 같은 API 등록의 Go 구현
│   └── lib/                          # 실행기의 공통 구현. 평소 직접 수정하지 않음
│
├── manifests/site.pp                 # ② Puppet 환경 시작점 (Foreman ENC가 Role 배정)
├── environment.conf                  # Puppet 모듈 경로
├── hiera.yaml                        # 설정값 조회 순서
├── data/                             # ★ 지속 관리할 설정값
│   ├── common.yaml                   # 모든 서버의 공통 기본값
│   ├── csp/                          # aws·gcp·kc별 값
│   └── deploy_env/                   # dev·prd별 값
├── site-modules/                     # 설정값을 실제 적용하는 Puppet 코드
│   ├── role/manifests/               # base·devops·data_infra·unmanaged 등 기능 묶음
│   └── profile/                      # 패키지·SSH·서비스 등 개별 기능
│       ├── manifests/                # Puppet 구현
│       ├── templates/                # 대상 서버 설정 파일의 EPP 원본
│       └── files/                    # 배포 파일·검증 도구
│
├── docs/                             # ③ 설계·절차
│   ├── README.md                     # 문서 목차
│   ├── DIRECTORY_GUIDE.md            # 지금 읽는 문서
│   ├── architecture/                # 전체 아키텍처·인증·연동 구조
│   │   └── dev-plan.yaml             # 서버·NLB·DB 계획값 (실행기가 읽지 않음)
│   ├── installation/                # 패키지 준비·NLB·단계별 구축·등록
│   ├── policy/                      # Role·관리 제외·서비스 제어 정책
│   └── operations/                  # 변경·점검·업데이트·백업·장애 대응
├── scripts/                          # 설치 서버의 환경 수집·설치 전 점검
├── tests/                            # ④ 코드·설치 계획 검증 (운영 서버 설치 단계 아님)
│   └── fixtures/                     # 테스트 전용 고정 입력
└── Gemfile / Gemfile.lock             # 개발·검증용 Ruby 의존성
```

일부 파일을 생략한 지도다. 설치 후 생성되는 `/etc/puppetlabs/` 등의 실행 경로와는 다르다.
`examples/`, `local/`, 외부 저장소 템플릿, 중복 실행 이름은 사용하지 않는다.

## 내가 할 일과 수정 위치

| 할 일 | 수정·실행 위치 |
| --- | --- |
| 관리 서버 설치값 입력 | bootstrap/config/server.json |
| 관리 서버 RPM·키 넣기 | bootstrap/packages/rpm/ + bootstrap/config/keys/ |
| 설치 실행 | bootstrap/server/의 5개 스크립트 |
| Agent 반입 파일·주소 설정 | bootstrap/packages/agent/ + bootstrap/config/agent/{OS}-{버전}-{CPU}.json |
| Agent 설치·설정 | bootstrap/agent/install.sh → config.sh |
| 최초 등록 API 연결 | bootstrap/user-data/ |
| 서버의 Role·팀·환경 변경 | Foreman Hostgroup/호스트 설정 |
| 계속 유지할 SSH·패키지·서비스 값 변경 | data/ |
| 새로운 관리 기능 구현 | site-modules/profile/ 후 필요한 Role에서 선택 |
| 설치할 패키지 이름 추가 | bootstrap/config/package-lists/ 및 server.json의 버전 |

## 두 가지 실행 흐름

```text
최초 설치
config/server.json + packages/rpm + config/keys → server/repo.sh → Java·제품 설치 → CA·configure
config/agent/{OS}-{버전}-{CPU}.json + packages/agent의 해당 OS·CPU 번들 → agent/install.sh --config 선택파일 → config.sh --config 동일파일

설치 후 지속 관리
Foreman이 Role 배정 → Role이 Profile 선택 → Hiera가 data의 값 조회
                   → OpenVox가 Catalog 생성 → Agent가 적용·보고
```

관리 서버의 로컬 repo는 **외부 다운로드 주소가 아니라 이미 반입한 RPM을 DNF에 연결하는 file:// 저장소**다.
Agent는 외부 repo를 등록하지 않고 번들의 RPM/DEB를 직접 설치한다. Ubuntu에는 DEB, Rocky/Amazon Linux에는 RPM을 사용한다.
설치는 [설치 시작 안내](../bootstrap/README.md), 이후 작업은 [운영·관리 안내](operations/README.md)를 따른다.

실제 리눅스 설치·설정·로그·인증서·DB 경로는 [서비스별 리눅스 경로](operations/LINUX_PATHS.md)를 따른다. 저장소의 폴더와 설치된 서비스 경로를 구분한다.

server.json의 directory_reference는 Linux 기본 경로를 확인하는 참고 목록이다. 새 입력에서 내부 TLS 사본 경로는 service_tls_paths로 지정하며 반입 파일 위치는 고정이다. repositories.local_path·repository_key_files는 이전 입력 호환용이다. 참고 목록을 수정해도 이 설정이 바뀌지 않는다.
