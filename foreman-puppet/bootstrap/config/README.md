# 설치 설정 디렉터리

```text
config/
├── version.json                 # 서버·Agent·PostgreSQL/RDS·Java 버전 기준
├── keys/                         # GPG 공개키·승인 주 지문
├── server/
│   ├── server_active.json        # CA 활성, 최초 구축 기본 입력
│   ├── server_standby.json       # CA 비활성, 후속 HA 준비용 입력
│   └── package-lists/            # 관리 서버 패키지 이름 목록
└── agent/
    ├── <OS>-<버전>-<CPU>.json     # 플랫폼별 설치 입력 16개
    └── <플랫폼>.manifest.sha256  # 승인 번들 해시 (반입 시 작성)
```

## 관리 서버의 CA 방식과 역할

| 속성 | Active | Standby |
| --- | --- | --- |
| ca_mode | internal_primary | internal_primary |
| ca_enabled | true | false |
| host_fqdn | {host_name}.host.internal | 같은 패턴 |
| puppet_certname | 공통 서비스 DNS | 같은 공유 인증서 신원 |
| server_certificate_sans | 공통 DNS·각 실제 호스트 이름을 포함할 추가 목록 | 동일 |

두 JSON은 ca_enabled만 다르다. 파일 이름보다 실제 Boolean 값으로 CA 역할을 결정한다.
ca_mode는 내장 CA 방식의 기존 선택값을 유지한 것이다. 이름에 primary가 있어도 ca_enabled=false면 CA 초기화를 허용하지 않는다. 다른 ca_mode 값은 아직 지원하지 않는다.
관리 서버 기본 입력은 server_active.json이다. Standby의 패키지 준비·설정 계획에는 --config로 server_standby.json을 명시한다. Agent에도 --config로 플랫폼 파일을 명시한다.

## 공유 서버 인증서와 CA 상태

host_fqdn은 로컬 hostname -s로 치환하고 puppet_certname은 공통 서비스 DNS를 사용한다. hostname -f와 실제 DNS는 host_fqdn에 맞춰 별도로 준비한다.
관리 서버 두 대는 동일한 서버 leaf 인증서·개인키를 사용할 계획이다. server_certificate_sans의 server1/server2 이름은 예시이므로 실제 두 호스트 FQDN으로 채운 뒤 최초 발급한다. 인증서 SAN에는 공통 LB 이름과 직접 호출할 두 서버 이름이 모두 필요하다.
OpenVox Server 9.2.0 내장 CA는 SAN의 와일드카드(*)를 허용하지 않는다. *.host.internal 대신 실제 호스트 FQDN을 지정한다. NLB 웹용 ACM 인증서는 내부 CA/서버 leaf와 별도로 유지한다.
이전 고유 certname 방식의 인증서가 이미 있으면 새 CA를 초기화하거나 키를 덮어쓰지 말고 공유 leaf 재발급/이전 절차를 별도로 진행한다.
EFS 마운트·공유 leaf 배치·CA 단일 실행/fencing·RDS 연결은 자동 구현돼 있지 않다. 전체 ssldir를 두 프로세스가 쓰기 공유하는 방식이 아니라 CA 상태와 공유 leaf 자료를 구분해 설계한다.

## 현재 실행 범위

Active는 기존 최초 단일 서버·로컬 DB 설치를 유지한다. Standby는 CA 비활성 answers 계획과 패키지 준비를 지원한다.
Standby ca-init는 오류로 차단하고 CA setup 명령을 생성하지 않는다. Standby의 전체 configure --apply도 RDS/EFS·CA 서비스 비활성 전환 검증이 구현될 때까지 차단한다. false를 true로 바꾸는 것만으로 장애 전환을 완료하지 않는다.
구성 변경 중 두 CA를 동시에 활성화하지 않는다. 같은 CA 상태·공유 leaf를 준비한 뒤 fencing·직접 검증·CA TG 변경 절차를 따른다.

## 이전 입력을 보관하고 있다면

기존 config/server.json 또는 config/server/server.json의 수정본은 백업·대조한 뒤 역할별 파일로 이관한다. 사용자 파일은 자동 이동·덮어쓰기하지 않는다.
이전 private JSON은 --config로 직접 지정할 수 있다. ca_enabled가 없는 이전 입력은 호환을 위해 기존 Active 동작을 유지하므로 Standby에 재사용하지 않는다.
Agent 루트 중복 agent.json은 제거했으며 노드별 고유 certname을 유지한다. 대상 Agent 인증서는 관리 서버의 공유 leaf와 다르다.

속성 설명은 [설치 상세](../REFERENCE.md), 실행 순서는 [설치 시작](../README.md), 실제 장애 전환은 [장애 대응](../../docs/operations/FAILURE_RUNBOOK.md)을 따른다.

## 패키지 버전은 한 곳에서 관리

server_active.json·server_standby.json·플랫폼별 Agent JSON에는 package_versions를 쓰지 않는다. version.json의 server/agent에서 버전 기준을 읽는다.
PostgreSQL은 server.postgresql-server=16.16와 database.major/rds_major=16으로 로컬→RDS 이전 기준을 맞췄다. 정확한 패키지 release는 승인 반입 파일에서 읽어 설치 시 고정한다. 이전 대상은 서울(ap-northeast-2)의 Aurora PostgreSQL Serverless v2(engine aurora-postgresql, class db.serverless, engine mode provisioned)다. rds_minor는 실제 생성 가능 옵션과 원본 버전을 대조해 정한다. 현재 실제 리전 API 결과를 조회한 것은 아니다.
Java 기준도 같은 파일에 있지만 설치 단계는 수동이다. [공통 버전 관리](../REFERENCE.md#공통-버전-관리)를 따른다.
