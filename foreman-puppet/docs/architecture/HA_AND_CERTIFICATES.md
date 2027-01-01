# 이중화와 인증서 운영 설계

이 문서는 배포 제안이다. LB, DB, CA, Foreman 또는 Puppet Server를 실제 생성하는
IaC나 서버 설정 파일은 아직 포함하지 않는다. Foreman 단독 + Puppet 연동을 대상으로 하며
Katello를 추가할 경우 동일한 HA 구조가 지원된다고 가정하지 않는다.
개발 VM 배치·설치 방식·통신과 미정 항목은 [관리 서버 구성](SERVER_TOPOLOGY.md)에 정리한다.

[단계별 구축·로컬 DB 이전](../installation/PHASED_ROLLOUT.md)을 함께 따른다.

## 최신 장애 대응 방향

현재 합의 기준, Foreman 웹/API는 NLB ACM → HTTP backend 80, 내부 서비스는 내장 CA의 서버 인증서와 NLB TCP 7443,
Agent는 내장 CA의 TCP passthrough를 사용한다. [ACM/내부 TLS](ACM_AND_BACKEND_TLS.md)를 따른다. 내장 CA는 관리 서버에 공동 배치하고 한 대만 활성화한다. Server2 도입 후 EFS 상태 공유를 검증하며, 장애 시 기존 CA 차단 → CA2 SSH 활성화·직접 검증 → CA TG 전환 순서로 승계한다. 전용 CA 서버 분리는 후속 고도화다.
세부 절차와 현재 구현의 차이는 [장애 대응](../operations/FAILURE_RUNBOOK.md)에 정리했다.
아래 사내 CA 직접 발급/위임 제안은 이전 설계 대안이다. 내장 CA에 그대로 적용된다고 가정하지 않는다.
현재 bootstrap은 최초 Server1의 명시적 내장 CA 초기화·구성을 지원한다. 백업·복구·Server2 전환 자동화와 실제 설치 검증은 후속 작업이다.

## 확정한 구축 단계

| 단계 | 관리 서버 구성 | 검증 대상 |
| --- | --- | --- |
| 1. 최초 구축 | 개발·운영 각각 LB + Server1 + 로컬 PostgreSQL 16 | 등록·TLS·Facts·ENC·Catalog·멱등성·백업 |
| 2. DB 분리 | 각 환경의 로컬 DB → RDS PostgreSQL 16, 기존 LB+Server1 유지 | 일관된 이전·복구·백업/PITR |
| 3. 서버 이중화 | 각 환경의 다른 AZ에 Server2 추가, CA는 단일 Active+수동 복구부터 검증 | N-1·DB/CA 장애·CA 타겟그룹 전환·복귀 |

관리 EC2 2대와 관리 대상 Agent 노드는 별도다. 서버 2대와 LB 외에도 DB·CA·키·작업 계층의
장애 대응을 구성해야 하며 아직 실제 HA가 검증된 상태는 아니다.
관리 서버 OS는 선택한 Foreman/Puppet 버전의 지원 목록에 따라 정한다.
관리 대상 Agent의 코드 검증 범위는 Ubuntu 20.04·22.04·24.04·26.04, Rocky 8·9, Amazon Linux 2·2023이며,
실제 Agent 패키지/이미지 동작은 별도로 검증한다.

```text
3단계 개발·운영 각각의 목표 구성
├── 내부 NLB
├── EC2 1 (AZ 1): Foreman + Compiler + Smart Proxy
├── EC2 2 (AZ 2): Foreman + Compiler + Smart Proxy
├── 공용 RDS PostgreSQL Multi-AZ 권장
└── CA: PKI 모델에 따른 단일 Active + 별도 장애 전환 설계
```

Foreman·내부 연동·Puppet·CA는 공통 DNS foreman.zootopia.test.internal을 사용하고 포트로 구분한다.
host 이름 server1.host.internal은 Server1 사설 IP를, 공통 서비스 이름은 NLB를 가리킨다. CA는 ca_port=28140이다. 이후 운영 LB/CA endpoint에는 운영용 이름을 사용한다.
개발·운영의 CA 키와 Agent 인증서는 별도로 관리하고, 개발 CA 개인키를 운영에 복제하지 않는다.
사내 Root CA는 공통이어도 별도 발급 CA와 허용 정책으로 개발·운영 신원을 구분한다.

## 인증서: NLB ACM·내부 서비스 PKI·OpenVox 내장 CA

Foreman 외부 웹/API 인증서는 NLB ACM에 적용하고, 서버 내부 서비스에는 OpenVox 내장 CA가 발급한 각 서버의 인증서를 사용한다.
Agent↔OpenVox Server는 내장 CA가 발급한 노드별 인증서로 상호 인증한다.
서버 최초 CA 생성은 bootstrap/server/ca-init.sh의 --apply에서만 명시적으로 수행한다.
기존 CA는 검증·보존하고 외부 PKI 설치/기존 Agent 인증서를 자동 변환하지 않는다.

| 구간 | 인증 자료 |
| --- | --- |
| 사용자/user-data → Foreman | NLB ACM 체인 검증 + 전용 계정/PAT, backend는 HTTP 80 |
| Puppet/Proxy → Foreman | ACM 종료 우회, NLB TCP 7443·내부 서비스 CA/인증서·허용 목록 |
| Foreman → 각 Proxy | 해당 host_fqdn:8443 직접 HTTPS·공유 leaf의 해당 호스트 SAN |
| Proxy → Puppet 관리 API | 내장 CA 신원·Server/CA API의 별도 인가 |
| Agent ↔ OpenVox Server/CA | 내장 CA의 노드별 인증서·체인·CRL |

bootstrap은 autosign=false로 시작한다. 인증서 승인과 첫 Agent 실행을 자동으로 수행하지 않는다.
관리 서버는 공유 leaf 인증서·개인키를 사용하고 대상 Agent 신원은 노드별로 고유하게 유지한다. 사내 CA 자료와 내장 CA 자료를 서로 덮어쓰지 않는다.
CA 만료·갱신·폐기·백업과 CRL 반영을 검증한다. 자동 갱신 활성화는 후속 검증 대상이다.
내장 CA는 단일 Active이고 3단계 Server2 추가 시 수동 상태 복구/CA 타겟그룹 전환부터 리허설한다.
[설치 절차](../../bootstrap/README.md), [장애 대응](../operations/FAILURE_RUNBOOK.md)을 함께 따른다.

사내 CA 직접 발급이나 중간 CA 위임은 기술적 대안이지만 현재 설치 기본값이 아니다.
발급자 변경은 기존 노드 신원·신뢰·갱신·CRL과 전체 CA 상태를 검토한 별도 이전 절차로 수행한다.

## 인증서 없이 통신한다는 옵션의 구분

표준 Agent/Server 구성은 mTLS이며 현재 Agent 구간은 OpenVox 내장 CA를 사용한다.
다만 인증서가 없는 요청을 허용하거나 특정 구간에서 TLS를 종료하는 옵션 자체는 존재한다.
아래는 기능 설명이며 해당 설정을 적용한 것은 아니다.

| 옵션 / 방식 | 실제 의미 | 인증서 없는 전체 Agent 운영인가 |
| --- | --- | --- |
| `auth.conf`의 `allow-unauthenticated: true` | 일치하는 API 규칙에서 인증된 이름을 확인할 수 없는 요청도 허용 | API 인가 규칙이다. TLS 수립·클라이언트 인증서 요구·Agent 부트스트랩을 모두 끄는 단일 옵션이 아님 |
| External SSL Termination | 프록시가 Agent 인증서를 검증하고 신원을 헤더로 전달. Puppet Server 백엔드는 HTTP 사용 가능 | 백엔드 구간에서 TLS를 생략하는 것이며 Agent↔프록시의 인증서가 없어지는 것은 아님 |
| `certificate_revocation = false` | 인증서 폐기 목록(CRL) 확인을 끔 | 인증서 자체나 서버/클라이언트 인증을 제거하지 않음 |
| `puppet apply` | 로컬에서 코드로 Catalog를 구성·적용 | Puppet Server 통신 인증서는 필요 없지만 현재 ENC/Agent-Server 흐름과 다름 |

따라서 “인증서 없이”가 HTTP 전송, 서버 인증서 검증 해제, 클라이언트 인증서 생략,
CA 서명 자동화 중 무엇을 뜻하는지 구분해야 한다. 일부 endpoint에서 인증서가 필요 없는 것과
Catalog·Facts·파일 다운로드·Report를 포함한 전체 Agent 실행이 동작하는 것도 다르다.
최초 CSR/CA 인증서 조회 등 부트스트랩 요청 역시 전체 관리 API의 무인증 운영과 구분한다.

미인증 관리 API를 열면 노드 신원과 권한을 보호할 별도 설계가 필요하다.
외부 TLS 종료의 인증 헤더는 프록시가 검증 결과로 생성하고 사용자 제공 헤더는 신뢰하지 않는다.
Puppet 백엔드에는 그 프록시만 접근하도록 제한한다.
현재 Agent 8140을 무인증 API나 TLS 종료 방식으로 바꾸지 않는다. 웹/API 443의 ACM 종료는 별개다.

공식 문서:

- [Puppet Server auth.conf](https://help.puppet.com/core/current/content/puppetcore/server/config_file_auth.htm)
- [External SSL termination](https://help.puppet.com/core/current/content/puppetcore/server/external_ssl_termination.htm)
- [Configuration Reference: certificate_revocation](https://help.puppet.com/core/current/Content/PuppetCore/Markdown/configuration.htm#certificate_revocation)

## 운영 HA 구성 단위

개발 검증 이후 운영 관리 구성을 다음 구조로 구축한다.
아래 구성은 운영 목표이며 개발 단일 서버에 먼저 적용하지 않는다.
CA 부분은 OpenVox 내장 CA의 단일 발급 신원과 상태를 유지하는 설계다.
아래 그림의 Foreman 1/Compiler 1과 Foreman 2/Compiler 2는 각각 같은 EC2에 공동 배치한다.
현재는 CA를 해당 EC2에 공동 배치하고 단일 Active/비활성 Standby로 검증한다. 별도 CA 서버는 추후 분리한다.
개발·운영 모두 1단계부터 LB+Server1+로컬 DB, 2단계 RDS 이전, 3단계 고정 EC2 2대로 전환한다. 세부 HA 복제/전환은 후속으로
정하고, 지금은 논리 endpoint와 상태 저장 경계를 분리한다. [LB/Scaling](LB_AND_SCALING.md) 참조.

```mermaid
flowchart TB
    A["Agents: AWS / GCP / KC"] -->|"443 등록"| FLB["같은 NLB / 443 ACM·7443·8140·28140 TCP"]
    U["운영자"] -->|"443"| FLB
    FLB -->|"443 TLS → 80 / 7443 TCP → 443"| F1["Foreman 1"]
    FLB -->|"443 TLS → 80 / 7443 TCP → 443"| F2["Foreman 2"]
    F1 --> DB["PostgreSQL HA endpoint"]
    F2 --> DB
    F1 --> R["필요한 경우 Redis HA / 작업 실행 계층"]
    F2 --> R
    A -->|"8140 TCP / TLS passthrough"| FLB
    FLB --> P1["Puppet Compiler 1"]
    FLB --> P2["Puppet Compiler 2"]
    P1 -->|"7443 / ENC·Facts·Reports"| FLB
    P2 -->|"7443 / ENC·Facts·Reports"| FLB
    A -->|"CA:28140"| FLB
    FLB -->|"CA 전용 TG:8140 / 활성 한 대만"| CA1["Server1: CA Active"]
    CA1 --- E["EFS Regional: CA 상태 / 검증 후 도입"]
    CA2["Server2: CA 비활성 Standby"] --- E
    G["검증된 Git 코드 릴리스"] --> P1
    G --> P2
```

내부 Foreman 주소는 1단계부터 foreman_service_fqdn:7443로 고정한다. 3단계에는 정상 Foreman으로 새 연결을 분산하되 앱/DB health·Compiler 통합 readiness를 검증해야 한다. [장애 예시](ACM_AND_BACKEND_TLS.md#장애-예시)를 따른다.

### 구성 요소별 방식

| 구성 요소 | 권장 방식 | 조건 |
| --- | --- | --- |
| Foreman UI / PAT API | 2대 Active/Active + ACM/TLS backend LB, 서비스 경로는 별도 | 같은 DB, 동일 버전·플러그인·암호화 키·세션 서명 비밀값 및 관련 설정 |
| Foreman PostgreSQL | 관리형 Multi-AZ DB 또는 검증된 Primary/Standby 구성 | 쓰기 endpoint 전환, 백업·복구, 복제 지연·데이터 손실 정책 검증 |
| Redis / 작업 실행 계층 | 사용하는 기능에 맞게 별도 HA | 캐시와 작업 큐의 요구를 구분. 플러그인/Dynflow의 작업 소유권·복구·중복 실행 검증 |
| Puppet Compiler | 2대 이상 Active/Active + L4 LB | 동일 코드·모듈·Hiera·ENC 연동. 공동 배치 단계는 선택한 한 대만 CA 활성, CA 분리 후 Compiler의 CA는 모두 비활성 |
| Puppet CA | 단일 Active + 복구 가능한 Standby | 동일 CA 신원, CA 상태 보존, 동시 기동 방지 및 전환 절차 |
| Smart Proxy | Compiler별 고유 Proxy, CA용 안정적인 Proxy endpoint | 등록된 Proxy의 신원과 기능을 유지. 일반 웹 서버처럼 무조건 LB 뒤에 묶지 않음 |
| LB / DNS / 코드 저장소·배포 | 자체 HA 또는 관리형 서비스 | 앞단 LB나 코드 배포 경로가 단일 장애점이 되지 않도록 설계 |

단일 CA 원칙은 Puppet Server 기본 구조에 따른 것이다. 위 Active/Standby 전환은
제품에 내장된 자동 CA 클러스터 기능이라고 가정하지 않는다.
Foreman DB를 RDS에 두어도 아래 CA 파일 상태가 자동으로 RDS에 저장되거나 복제되지는 않는다.
CA 키·체인 외에도 서명 인증서, CSR, serial, inventory, CRL 등 선택한 버전의 CA 상태를
일관되게 복구해야 한다. 두 CA를 동시에 쓰기 가능하게 실행하지 않는다.
공유 스토리지를 쓴다면 스토리지 자체 HA와 fencing이 필요하다.
백업만 준비한 경우에는 자동 HA가 아니라 복구 시간만큼 중단되는 DR 구성이다.

자체 구축 DB/Redis의 장애 판단에 합의 시스템을 사용한다면 2대만으로 과반수와
네트워크 단절을 해결한다고 가정하지 않는다. 필요한 3개 투표 노드/장애 도메인 또는
관리형 서비스의 장애 전환 구성을 따로 준비한다.

### Puppet LB와 인증서

- Agent의 `server`는 `puppet.example.internal` 같은 안정적인 LB 이름을 사용한다.
- `ca_server`는 공통 서비스 DNS를 사용하고 `ca_port=28140`으로 Compiler 풀과 분리한다.
- 현재 두 관리 서버는 동일한 leaf certname·인증서·개인키를 사용한다. 공유 인증서 SAN에는 공통 LB 이름과 직접 호출할 두 호스트 이름을 포함한다.
- L4 LB에서 TLS를 통과시켜 Compiler가 Agent 인증서를 직접 검증하도록 구성한다.
- L7 TLS 종료가 필요하면 Puppet의 External SSL Termination 절차와 신뢰할 프록시의
  인증 헤더·접근 제한을 별도로 설계한다. 웹 서버 TLS 설정만으로 대체하지 않는다.
- Compiler별 ENC 인증서와 Foreman의 허용·신뢰 설정을 일치시키고 모든 Facts/Report를
  같은 Foreman 서비스 endpoint로 보낸다.

### 코드 배포와 장애 처리

한 Puppet 코드 환경에 대해 모든 Compiler에 같은 Git commit의 코드·Hiera를 배포한다.
배포 중 서로 다른 코드를 제공하지 않도록 대상 노드를 LB에서 제외하고 배포·검증한 뒤
다시 편입하거나, 동등한 원자적 릴리스/환경 전환 절차를 마련한다.
환경 캐시 갱신도 포함해 Compiler 간 환경 목록과 Class 목록을 일치시킨다.

장애의 영향은 다음과 같이 구분한다.

| 장애 | 예상 영향 |
| --- | --- |
| Compiler 한 대 | 정상 Compiler로 전환. LB 상태 검사와 여유 용량 필요 |
| Foreman 한 대 | 정상 Foreman으로 UI/API/ENC 전환 |
| Foreman 전체 또는 DB | 신규 등록·ENC·Facts/Report 처리에 영향. 최신 Catalog 컴파일 지속을 보장하지 않음 |
| CA | 신규 등록·서명·갱신·폐기에 영향. 유효한 기존 인증서의 일반 Catalog 요청은 다른 의존성이 정상이고 CRL 검증 조건을 충족하면 계속 가능 |
| 관리 클러스터 전체 | 새 설정 전달 중단. Agent의 기존 캐시 사용 여부는 Agent 정책에 따름 |

운영 단계에서는 한 CSP의 서로 다른 AZ/장애 도메인에 관리 서버를 분산하고 AWS/GCP/KC 노드가
VPN/사설 연결로 접근하도록 설계한다. CSP 전체 장애까지 대응해야 하면 다른 리전/CSP에
복구 가능한 별도 관리 클러스터와 DNS 전환 절차를 추가한다.
여러 CSP 사이에 DB 쓰기를 분산하는 구성을 초기 전제로 삼지 않는다.

## 도입 시 확인

- Foreman 단독/플러그인 조합의 다중 인스턴스·작업 실행 지원 확인
- CA 상태의 일관된 복제와 fencing, 키 보호, 전환·복귀 리허설
- Foreman DB·암호화 키·세션 비밀값·인증서 및 코드 버전의 복구 가능성 확인
- Compiler 및 Foreman 한 대 중단, DB 전환, CA 전환 중 등록·적용·Report 시험
- 대상 노드 수·실행 주기·Catalog 컴파일 비용에 따른 CPU/RAM 및 N-1 용량 산정
- 허용 중단 시간(RTO)과 허용 데이터 손실(RPO)을 정한 뒤 동기/비동기 복제 및 자동 전환 범위 결정

## 근거 문서

- [Puppet: Certificate authority and SSL](https://help.puppet.com/core/current/Content/PuppetCore/ssl_certificates.htm)
- [Puppet: External CA](https://help.puppet.com/core/current/content/puppetcore/config_ssl_external_ca.htm)
- [Puppet: Scaling Puppet Server](https://help.puppet.com/core/current/Content/PuppetCore/server/scaling_puppet_server.htm)
- [Foreman: Multiple Foreman instances](https://theforeman.org/manuals/3.18/index.html#5.8MultipleForemaninstances)

참고한 Puppet 현행 문서와 이 저장소의 컴파일 검증 버전(8.10.0)은 다를 수 있다.
실제 배포할 Foreman/Puppet 버전을 고정한 후 인증서·HA·설정 경로의 호환성을 검증한다.

## CA 저장소·전용 서버 분리의 구현 경계

EFS Regional은 CA 전체 상태의 저장소 후보이며 OpenVox의 자동 CA 클러스터 기능이 아니다. 마운트·권한/SELinux·일관성·전환을 검증하기 전에는 도입 완료로 보지 않는다.
실제 cadir와 승인한 관리 서버 공통 leaf 자료를 구분해 공유한다. 전체 ssldir의 동시 쓰기는 피하고 마운트·접근 경로를 검증한다. EFS 미마운트 시 빈 경로에 CA를 생성하지 못하도록 막는다. EFS 외부의 일관된 암호화 백업도 유지한다.

전용 CA로 옮길 때 같은 CA 신원·최신 상태·공통 endpoint/SAN을 유지하면 기존 Agent 인증서를 재발급할 필요가 없다.
이전 Active를 차단하고 새 CA 직접 검증 후 CA TG만 변경하되 Proxy의 CA/Puppet API 연동도 재검증한다.
리전 DR에는 별도 리전의 상태 복구·endpoint·DNS 전환이 필요하며 EFS Regional만으로 해결되지 않는다.
수동 전환, SSM 없는 외부 Runner 자동화와 전용 서버 이전의 기준은 [장애 대응](../operations/FAILURE_RUNBOOK.md)이다. 현재 EFS·Standby·전환 실행 코드는 미구현이다.
