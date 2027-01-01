# 문서 안내

**최초 구축과 설치 후 운영을 나눠 읽는다.**

| 하려는 일 | 진입 문서 | 담당 내용 |
| --- | --- | --- |
| 파일 구조 파악 | [디렉터리 안내](DIRECTORY_GUIDE.md) | 폴더·수정할 파일 |
| 최초 서버 설치 | **[설치 시작 안내](../bootstrap/README.md)** | 버전·반입 파일·로컬 repo·입력·Java·설치·완료 확인 |
| 설치 후 계속 관리 | **[운영·관리 안내](operations/README.md)** | 노드 수명 주기·코드 변경·보안 업데이트·백업·복구 |
| 구조 이해 | [전체 아키텍처](architecture/ARCHITECTURE_GUIDE.md) | 구성 요소·통신·이중화 설계 |

## 상세 문서의 역할

| 문서 | 필요한 때 |
| --- | --- |
| [설치 사전 조건](installation/DEV_SERVER_INSTALL.md) | OS·자원·DNS·기존 서비스 점검 |
| [폐쇄망 다운로드 상세](installation/OFFLINE_INSTALLATION.md) | 외부 번들·의존성·서명·module metadata 준비 |
| [맥북 AI 요청서](installation/MACOS_RPM_BUNDLE_AI_REQUEST.md) | 외부 다운로드 작업을 다른 AI에게 전달 |
| [Agent 14개 조합](installation/OS_COMPATIBILITY.md#대상-agent-다운로드-목록) | 대상 OS/CPU별 패키지·예외 |
| [설치 기술 상세](../bootstrap/REFERENCE.md) | 실행기 보호 조건·Agent 설정·런타임 교체 |
| [NLB 설정](installation/NLB_CONFIGURATION.md) | Listener·Target Group·SG·Health 기준 |
| [리눅스 서비스 경로](operations/LINUX_PATHS.md) | 설치·설정·로그·CA·키·DB 위치와 실제 확인 명령 |
| [장애 대응](operations/FAILURE_RUNBOOK.md) | 수동 CA 전환·EFS/백업 복구 분기·추후 전용 CA 이전·자동화 설계 |

**서버 버전·실행 순서는 설치 시작 안내**, **반복 관리 순서는 운영·관리 안내**가 기준이다.
아키텍처 문서는 역할/설계, 정책 문서는 Role·적용 제외·서비스 정책을 담당한다.
AI 요청서는 작업 인계용이며 직접 설치 실행서나 설치 성공 기록이 아니다.

<details>
<summary>전체 문서 목록 — 필요할 때 펼치기</summary>


### 아키텍처

| 문서 | 내용 |
| --- | --- |
| [ACM_AND_BACKEND_TLS.md](architecture/ACM_AND_BACKEND_TLS.md) | 1단계부터 사용하는 NLB 443·7443·8140·28140 |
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
| [OFFLINE_INSTALLATION.md](installation/OFFLINE_INSTALLATION.md) | 외부 다운로드·의존성·서명 검증 상세 |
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
| [README.md](operations/README.md) | 운영·관리 시작 안내 |
| [DEPLOYMENT_MODEL.md](operations/DEPLOYMENT_MODEL.md) | 이미지·부트스트랩·지속 관리의 역할 |
| [FAILURE_RUNBOOK.md](operations/FAILURE_RUNBOOK.md) | 장애 대응 |
| [PUPPET_CODE.md](operations/PUPPET_CODE.md) | Puppet 코드 구성 |


</details>

## CA 관련 문서 읽는 순서

[단계별 구축](installation/PHASED_ROLLOUT.md)에서 현재 공동 배치와 후속 전용 CA 분리 시점을 확인한다.
[인증서·HA](architecture/HA_AND_CERTIFICATES.md)는 구성 원칙, [장애 대응](operations/FAILURE_RUNBOOK.md)은 전환·복구의 단일 기준이다.
[설치 시작 안내](../bootstrap/README.md)는 현재 코드의 설치 범위만 설명하며 EFS·Standby·자동 전환이 구현됐다는 의미는 아니다.
