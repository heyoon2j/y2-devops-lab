# 문서 안내

처음에는 아래 세 문서만 보면 된다.

| 순서 | 문서 | 알 수 있는 것 |
| --- | --- | --- |
| 1 | [디렉터리 안내](DIRECTORY_GUIDE.md) | 폴더 역할·어느 파일을 수정하는지 |
| 2 | [설치 시작 안내](../bootstrap/README.md) | 입력 준비·plan·설치 순서 |
| 3 | [전체 아키텍처](architecture/ARCHITECTURE_GUIDE.md) | Foreman·OpenVox·Agent 연결 구조 |

## 지금 필요한 문서

- 관리 서버 준비: [패키지·버전 표](../bootstrap/README.md#설치할-패키지)

- 대상 Agent 준비: [OS·CPU별 14개 조합 표](installation/OS_COMPATIBILITY.md#대상-agent-다운로드-목록)

- 패키지 반입: [폐쇄망 절차](installation/OFFLINE_INSTALLATION.md) · [맥북 작업 AI 요청서](installation/MACOS_RPM_BUNDLE_AI_REQUEST.md)
- 네트워크: [NLB·Target Group·SG](installation/NLB_CONFIGURATION.md)
- 설정 정책: [Role](policy/ROLES.md) · [적용 제외](policy/MANAGEMENT_CONTROLS.md)
- 운영 중 문제: [장애 대응](operations/FAILURE_RUNBOOK.md)
- 세부 분류표·예제·TODO: [프로젝트 상세 참고](architecture/PROJECT_REFERENCE.md)

문서는 architecture(설계), installation(구축), policy(정책), operations(운영)에 있다.
각 문서의 그림은 해당 주제의 설명이며, NLB 실제 설정값은 NLB 설정 문서에서 확인한다.

<details>
<summary>전체 문서 목록 — 필요할 때 펼치기</summary>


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
| [MACOS_RPM_BUNDLE_AI_REQUEST.md](installation/MACOS_RPM_BUNDLE_AI_REQUEST.md) | 맥북 x86_64 컨테이너 번들 생성을 AI에게 맡기는 요청서 |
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


</details>
