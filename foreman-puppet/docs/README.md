# 문서 안내

현재 관리 서버 목표는 **Rocky Linux 9 ARM64 (`aarch64`)**다. 관리 서버의 Foreman/OpenVox/DB 조합은 검증 전이다.
Ubuntu용 server.json은 참고 예제다. Rocky 9는 server-rocky9.json으로 계획을 확인하고 패키지·저장소를 확정한다.
Rocky 9 코드 분기는 구현했으며 제품 지원·실제 설치 확인은 다음 구축 작업에서 수행한다. 이 문서 정리는 지원 검증 완료를 의미하지 않는다.

폐쇄망 구축은 [오프라인 설치 준비](installation/OFFLINE_INSTALLATION.md)부터 확인한다. 폐쇄망에서는 existing 저장소 모드와 로컬 GPG 키를 지정한다.

## 먼저 읽는 순서

1. [전체 아키텍처](architecture/ARCHITECTURE_GUIDE.md): Foreman·Smart Proxy·Compiler 역할과 배치
2. [OS 호환성](installation/OS_COMPATIBILITY.md): 관리 서버와 대상 Agent의 지원 범위 구분
3. [단계별 구축](installation/PHASED_ROLLOUT.md) → [개발 서버 설치 준비](installation/DEV_SERVER_INSTALL.md)
4. [NLB 설정](installation/NLB_CONFIGURATION.md): Listener·Target Group·SG·초기 헬스 체크
5. [Role 정책](policy/ROLES.md) → [파일 따라가기](architecture/WALKTHROUGH.md)
6. [배포와 지속 관리](operations/DEPLOYMENT_MODEL.md) → [장애 대응](operations/FAILURE_RUNBOOK.md)

## 디렉터리 역할

```text
docs/
├── README.md         # 문서 목차·읽는 순서·기준 문서
├── architecture/     # 구성 요소·관계도·배치·인증서·이중화 설계
├── installation/     # OS 확인·설치 준비·등록·NLB 구성 절차
├── policy/           # Role·적용 제외·서비스·SSH 관리 정책
└── operations/       # 코드 배포·Agent 운영·장애 대응
```

프로젝트 전체에서 `bootstrap/`은 최초 설치·등록, `site-modules/`는 Puppet 코드,
`data/`는 Hiera 설정값, `server/`는 인프라 계획 입력, `tests/`는 검증을 담당한다.

## 주제별 기준 문서

- NLB Listener/TG·SG·Health 설정은 **NLB_CONFIGURATION.md**, 인증서 소유와 통신 경계는 **ACM_AND_BACKEND_TLS.md**를 기준으로 한다.
- 서버 배치는 **SERVER_TOPOLOGY.md**, 구축 단계·DB 이전은 **PHASED_ROLLOUT.md**를 기준으로 한다.
- Facts와 Foreman 파라미터의 분리는 **LOOKUP_AND_REGISTRATION.md**, Role 목록은 **ROLES.md**를 기준으로 한다.
- 장애 시 실행 절차는 **FAILURE_RUNBOOK.md**를 기준으로 한다. 다른 문서의 그림·예시는 기준 문서를 보충한다.
- 웹은 NLB TLS 443 → HTTP 80, 내부 Foreman 연동은 TCP 7443 → HTTPS 443, Agent는 TCP 8140 passthrough다.
  웹 HTTP offload의 HTTPS 인식·헤더 설정과 앱/DB readiness는 아직 실제 검증 전이다.

## 문서 목록

### 아키텍처

| 문서 | 내용 |
| --- | --- |
| [ACM_AND_BACKEND_TLS.md](architecture/ACM_AND_BACKEND_TLS.md) | 1단계부터 사용하는 NLB 443·7443·8140 |
| [ARCHITECTURE_GUIDE.md](architecture/ARCHITECTURE_GUIDE.md) | Foreman / OpenVox 구성과 아키텍처 |
| [CAPACITY_PLAN.md](architecture/CAPACITY_PLAN.md) | AWS 배치와 노드 규모에 따른 단계별 구성 |
| [ENVIRONMENTS.md](architecture/ENVIRONMENTS.md) | Host Group과 Puppet Environment |
| [HA_AND_CERTIFICATES.md](architecture/HA_AND_CERTIFICATES.md) | 이중화와 인증서 운영 설계 |
| [LB_AND_SCALING.md](architecture/LB_AND_SCALING.md) | 개발·운영 공통 LB와 확장 경계 |
| [LOOKUP_AND_REGISTRATION.md](architecture/LOOKUP_AND_REGISTRATION.md) | 설정 조회 관계와 등록 성공 확인 |
| [SERVER_TOPOLOGY.md](architecture/SERVER_TOPOLOGY.md) | 관리 서버 구성 정리 |
| [WALKTHROUGH.md](architecture/WALKTHROUGH.md) | 파일로 따라가는 개발 GPU 서버 예시 |

### 구축

| 문서 | 내용 |
| --- | --- |
| [MACOS_RPM_BUNDLE_AI_REQUEST.md](installation/MACOS_RPM_BUNDLE_AI_REQUEST.md) | 맥북 ARM64 컨테이너 번들 생성을 AI에게 맡기는 요청서 |
| [OFFLINE_INSTALLATION.md](installation/OFFLINE_INSTALLATION.md) | 폐쇄망 수집·다운로드·반입·검증 순서 |
| [DEV_SERVER_INSTALL.md](installation/DEV_SERVER_INSTALL.md) | 1단계 개발 서버 설치 준비 |
| [NLB_CONFIGURATION.md](installation/NLB_CONFIGURATION.md) | NLB · Target Group 설정 |
| [OS_COMPATIBILITY.md](installation/OS_COMPATIBILITY.md) | 관리 대상 OS와 엔진 선택 |
| [PHASED_ROLLOUT.md](installation/PHASED_ROLLOUT.md) | 개발·운영 공통 단계별 구축 계획 |
| [USER_DATA_REGISTRATION.md](installation/USER_DATA_REGISTRATION.md) | user-data Foreman 등록 |

### 정책

| 문서 | 내용 |
| --- | --- |
| [MANAGEMENT_CONTROLS.md](policy/MANAGEMENT_CONTROLS.md) | 적용·제외와 서비스 실행 정책 |
| [ROLES.md](policy/ROLES.md) | 서버 Role 구성 |
| [ROLE_LIFECYCLE.md](policy/ROLE_LIFECYCLE.md) | Role별 최초 설정과 지속 관리 |
| [SERVICE_CHANGE_POLICY.md](policy/SERVICE_CHANGE_POLICY.md) | 서비스 설정 변경의 반영 정책 |
| [SSH_PROFILE.md](policy/SSH_PROFILE.md) | SSH 설정 Profile |
| [SYSTEM_POLICIES.md](policy/SYSTEM_POLICIES.md) | CSP별 시스템 정책과 팀 표시 |

### 운영

| 문서 | 내용 |
| --- | --- |
| [AGENT_OPERATIONS.md](operations/AGENT_OPERATIONS.md) | Agent 실행 설정과 운영 정책 초안 |
| [DEPLOYMENT_MODEL.md](operations/DEPLOYMENT_MODEL.md) | 이미지·부트스트랩·지속 관리의 역할 |
| [FAILURE_RUNBOOK.md](operations/FAILURE_RUNBOOK.md) | 장애 대응 |
| [PUPPET_CODE.md](operations/PUPPET_CODE.md) | Puppet 코드 구성 |

