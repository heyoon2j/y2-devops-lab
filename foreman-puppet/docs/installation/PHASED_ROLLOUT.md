# 개발·운영 공통 단계별 구축 계획

> **관리 서버 현황:** 관리 서버 전환 목표는 Rocky Linux 9 x86_64다. Foreman·플러그인·Smart Proxy·OpenVox Server·PostgreSQL의 이 조합 지원 및 패키지 제공은 아직 검증하지 않았다. bootstrap·설정·사전 점검은 Rocky 9 x86_64 입력을 처리한다. 현재 설치 입력은 bootstrap/config/server/server_active.json의 Rocky 9 x86_64 구성이다. 실제 RPM 제공·설치는 미검증이다. Agent 지원 표와 관리 서버 설치 지원은 별개다.

상태: 현재 합의한 ACM/NLB·CA 공동 배치와 후속 전용 CA 분리 계획. 개발·운영을 각각 분리하고 두 환경 모두 같은 순서로 진행한다.
실제 LB/EC2/RDS 생성·설치·DB 이전·장애 전환은 아직 수행하지 않았다.
개발에서 먼저 검증한 절차를 운영에 적용하되, 운영 구축을 3단계까지 기다리는 계획은 아니다.

| 단계 | 개발 | 운영 | 완료 기준 |
| --- | --- | --- | --- |
| 1. 최초 구축 | 내부 NLB + Server1 + 로컬 PostgreSQL 16 | 별도 내부 NLB + Server1 + 별도 로컬 PostgreSQL 16 | 등록·ENC·Facts·Catalog·Report·멱등성·제외·백업 검증 |
| 2. DB 분리 | NLB + Server1 + 개발 Aurora PostgreSQL Serverless v2 (16 계열) | 운영 NLB + Server1 + 운영 Aurora PostgreSQL Serverless v2 (16 계열) | 일관된 DB 이전·접속 전환·백업/PITR·복구 검증 |
| 3. 서버 이중화 | 기존 NLB + 다른 AZ의 Server1/2 + 개발 RDS | 기존 운영 NLB + 다른 AZ의 Server1/2 + 운영 RDS | 코드/비밀값 일치·N-1·DB 전환·CA 복구 검증 |

Server1/2에는 Foreman·Puppet 플러그인·Smart Proxy·OpenVox Server를 공동 배치한다.
개발·운영의 서버·DB·endpoint·CA 신원·등록 자격증명은 공유하지 않는다.
개발 대상은 1,000~2,000대, 운영은 약 250대지만 단일 서버가 이 규모를 처리한다고 보장하지 않는다.
대표 1~몇 대부터 검증하고 측정된 부하로 확대한다. N-1 전체 규모 시험은 3단계에서 한다.

## 1단계: LB + Server1 + Local DB

```mermaid
flowchart LR
    U["운영자 / user-data 등록"] -->|"443"| L["환경별 내부 NLB"]
    A["대상 Agent"] -->|"8140"| L
    L -->|"TLS 443 → TCP 80 / ACM"| F["Server1: Foreman + Puppet 플러그인"]
    L -->|"TCP 8140 passthrough"| P["Server1: OpenVox Server"]
    F --> D["Server1: 로컬 PostgreSQL 16"]
    F --> S["Server1: Smart Proxy"]
    P -->|"ENC / Facts / Report:7443"| L
    S -->|"Foreman 연동:7443"| L
    L -->|"내부 서비스 TCP 7443 → TCP 443"| F
    A -.->|"CA TCP 28140"| L
    L -.->|"CA 전용 TG → 8140"| C["Server1: 단일 Active CA"]
```

NLB를 처음부터 두되 Target Group에는 Server1 한 대만 등록한다. LB가 있어도 Server1과
로컬 DB는 단일 장애점이다. 서버 중단 시 대체 서버에 DB·코드·설정·비밀값·인증 자료를 복구해야 한다.

- 웹/API는 NLB TLS 443(ACM) → TCP target 80 (HTTP), Agent는 TCP 8140 passthrough로 분리한다.
- ENC/Facts/Report·Proxy→Foreman은 foreman_service_fqdn:7443의 TCP passthrough로 연결한다. [ACM/내부 TLS](../architecture/ACM_AND_BACKEND_TLS.md)를 따른다.
- 7443의 TCP Target Group은 client IP preservation을 끄고 관리 서버만 접근하도록 제한한다.
- CA는 공통 NLB의 TCP28140 → 활성 CA:8140으로 연결하며 일반 Compiler TG와 분리한다.
- NLB 동일 대상 hairpin·cross-zone·SG·TLS SAN·내부 API 연동을 [LB 설계](../architecture/LB_AND_SCALING.md)대로 검증한다.
- VM에 OS 패키지로 직접 설치한다. 실제 관리 서버 전환 목표는 Rocky Linux 9 x86_64이며, 관리 서버는 Rocky 9 x86_64로 통일했으므로 지원 조합·패키지 검증부터 수행한다.
- 8 vCPU·32 GiB RAM·100 GiB SSD는 시작 후보이고 확정 성능이 아니다. JVM·DB·디스크·Report 부하를 측정한다.
- 로컬 DB는 같은 EC2의 Foreman만 사용한다. 외부 Agent에 DB 포트를 열지 않는다.
- 로컬 DB·CA·비밀값의 복구 가능한 백업을 EC2 밖에 보관한다.
- 내장 CA 초기화·설정과 백업/복구 경계는 [장애 대응](../operations/FAILURE_RUNBOOK.md)을 따른다.

### 처음부터 유지할 접속 이름

| 이름 예시 | 1단계 | 2단계 | 3단계 |
| --- | --- | --- | --- |
| foreman.zootopia.test.internal:443 | 개발 NLB 443, Server1 | 유지 | Server2를 같은 TG에 추가 |
| foreman.zootopia.test.internal:7443 | 같은 NLB TCP 7443, Server1 | 유지 | Foreman 서비스 TG에 Server2 추가 |
| foreman.zootopia.test.internal:8140 | 개발 NLB 8140, Server1 | 유지 | Server2를 같은 TG에 추가 |
| 공통 서비스 DNS:28140 | CA TG → Server1:8140 | 유지 | 수동 승계·검증 후 CA TG 대상만 전환 |
| Foreman DB 연결 | 로컬 PostgreSQL | Aurora 클러스터 writer endpoint | 같은 환경의 두 Foreman이 같은 Aurora 클러스터 사용 |
| Puppet 코드 | 검증 commit | 동일 commit 유지 | 두 Compiler에 동일 commit 배포 |

운영은 별도 운영용 이름을 사용한다. 실제 FQDN·SAN·certname은 설치 전 확정한다.
논리 이름이 같아도 CA 신원·서비스 인증서·DNS TTL은 자동으로 변경되지 않는다.

### 지금 이어서 할 작업

1. 환경별 웹/내부 서비스 FQDN·NLB 443/7443/8140/28140 TG·기존 서버 OS/사양·네트워크·ACM 인증서·backend 서비스 인증서·Agent 인증 경로를 확정한다.
2. Server1에 로컬 DB 포함 설치 절차를 준비하고 NLB를 통한 웹/API·Agent 연결을 검증한다.
3. [user-data Foreman 등록 실행기](USER_DATA_REGISTRATION.md)에 따라 승인된 비밀 공급 경로에서 PAT를 전달하고 신규 생성·중복 실패 처리를 실제 개발 서버에서 검증한다. 공통 등록 서비스는 고도화 TODO다.
4. csp Host Group, 단일 Role, deploy_env/team/dr_site와 Boolean puppet_managed를 ENC로 확인한다.
5. 대표 Agent로 최초 적용과 최신 Report, 두 번째 무변경·드리프트 교정·제외를 확인한다.
6. SSH는 [SSH Profile](../policy/SSH_PROFILE.md)의 전제조건·새 로그인 검증 후 활성화한다.
7. 개발 검증 절차를 별도 운영 Server1에 적용하고 소수 노드부터 도입한다.

## DB 엔진 권장안

**로컬은 Rocky9 AppStream PostgreSQL 16, 이전 대상은 서울(ap-northeast-2)의 Aurora PostgreSQL Serverless v2 16 계열**로 계획한다. 기존 일반 RDS for PostgreSQL 이전 후보를 대체한다.
공통 version.json의 database.rds_engine은 aurora-postgresql, instance class는 db.serverless다. Serverless v2의 클러스터 engine mode는 provisioned이며 Serverless v1의 serverless 모드와 혼용하지 않는다.

PostgreSQL16 계열은 Aurora Serverless v2 대상이지만, **현재 서울 리전에서 주문 가능한 정확한 minor는 아직 조회하지 못했다.** 아래 AWS API 결과로 확정하며 rds_minor를 null로 유지한다. region/engine/class를 기록한 것이 AWS 생성이나 가용 버전 실측을 뜻하지 않는다.
공통 server.postgresql-server=`16.16-1.module+el9.9.0+40523+330be0f8`는 사용자가 공식 링크로 확인한 전체 VERSION-RELEASE 고정값이다. 로컬과 Aurora는 같은 major를 유지하고 대상 엔진 버전·pg_dump/pg_restore·extension·encoding/locale/collation·권한·TLS·Foreman5.0.1 연동을 실제로 시험한다.
Aurora의 PostgreSQL 호환 버전이나 AWS 서비스 제공 여부만으로 Foreman의 공식 지원·실기 통합을 보장하지 않는다. DB 이전과 major 업그레이드는 분리한다.

Aurora의 클러스터 스토리지 복제와 DB 인스턴스 장애 전환은 구분한다. 운영은 다른 AZ의 reader와 writer 전환을 검토하고 endpoint·ACU 범위·연결 풀·장애/부하 시험을 별도 확정한다. 일반 RDS Multi-AZ DB instance의 Primary/Standby 모델을 그대로 적용하지 않는다.
MySQL 호환 Aurora나 실제 DB 구축 자동화는 이 단계에 추가하지 않는다.

참고: [Aurora Serverless v2 지원 조건](https://docs.aws.amazon.com/AmazonRDS/latest/AuroraUserGuide/aurora-serverless-v2.requirements.html),
[인스턴스 생성 가능 옵션 조회](https://docs.aws.amazon.com/cli/latest/reference/rds/describe-orderable-db-instance-options.html).

## 2단계: Local DB → RDS (Server1 유지)

DB 이전과 Foreman/엔진 버전 변경을 분리한다. 다음은 체크리스트이며 자동 마이그레이션 스크립트가 아니다.

1. 서울 리전의 동일 환경용 Aurora PostgreSQL Serverless v2 16.x 클러스터와 db.serverless writer를 준비한다. private 접근·SG·TLS·권한·extension·백업/PITR·ACU 범위·연결 풀을 검증한다.
   로컬/대상 버전에 맞는 pg_dump/pg_restore로 먼저 시험 복원한다.
2. DB뿐 아니라 Foreman 암호화 키·세션 비밀값·설정·코드 commit·인증서·CA 상태를 백업한다.
3. 최종 이전 중 웹/API/등록·ENC·Facts/Report·백그라운드 작업 등 DB 쓰기를 멈추고 차단을 확인한다.
   허용 중단 시간과 Agent 실패/재시도 동작을 미리 정한다.
4. 일관된 최종 dump를 RDS로 복원하고 권한·스키마·주요 데이터·시퀀스를 확인한다.
   RDS의 제한된 관리자 권한에 맞춰 owner/ACL 복원을 조정한다.
5. Server1의 Foreman DB 연결을 RDS로 변경하고 NLB를 통한 API/ENC·Catalog·Report를 검증한다.
   같은 데이터를 양쪽 DB에 동시에 쓰지 않는다. 기존 로컬 DB는 쓰기를 막아 보관한다.
6. 이전 완료 후 로컬 DB 자동 기동·설치 자동화의 DB 재생성을 비활성화한다.
   현재 bootstrap의 db_manage=true/localhost 원본도 RDS 구성에 맞게 바꿔야 하며 이 변경 자동화는 후속이다.

RDS에 새 쓰기를 받기 전에는 검증 실패 시 기존 로컬 DB로 복귀할 수 있다.
새 쓰기를 받은 뒤에는 옛 로컬 DB에 단순 재접속하지 않는다. 쓰기를 멈추고 최신 데이터 역이전/복구를
시험한 절차로 수행해야 한다. 개발 DB를 운영 DB로 복사하는 절차가 아니다.

## 3단계: Server2 추가·이중화 (CA 포함)

1. 다른 AZ에 같은 검증 버전의 Server2를 설치하고 같은 환경의 RDS에 연결한다.
2. Foreman 암호화/세션 비밀값과 코드·모듈·Hiera commit은 일치시킨다. 관리 서버 leaf certname·인증서·개인키는 공유하되 각 host_fqdn과 Proxy 주소는 구분한다.
3. DB 스키마 초기화/업그레이드는 한 곳에서만 수행한다. Smart Proxy도 고유 주소로 각각 등록한다.
4. Server2의 TLS·ENC·Class·Catalog·CRL·Report를 확인한 뒤 기존 NLB TG에 편입한다.
5. CA는 Server1 활성/Server2 비활성으로 공동 배치한다. EFS Regional의 CA 상태 공유는 적합성·권한·마운트 실패 동작을 검증한 뒤 도입한다.
   기존 CA 차단 → CA2 SSH 스크립트의 상태 확인·활성화·직접 API 검증 → CA TG 전환(API/콘솔)을
   [장애 대응](../operations/FAILURE_RUNBOOK.md)에 따라 리허설한다. EFS가 정상이면 백업을 덮어쓰지 않고 기존 상태를 승계하며, 손상 시에만 검증한 백업 복구 절차로 분기한다. 두 CA 동시 발급이나 자동 HA를 가정하지 않는다.
6. EC2 한 대 중단·N-1 부하·DB 복원/장애 전환·CA 장애·신규 등록을 시험한다.
   Aurora writer만 한 대라면 장애 시 대체 reader를 사용한 빠른 전환 구성이 없으므로 DB compute 장애 복구도 별도로 시험한다. CA 복구 시간·RPO도 별도로 기록한다.

## 후속 고도화: API Gateway + Lambda 인증·등록

user-data의 Foreman 직접 PAT 등록에서 **API Gateway + Lambda 기반 신원 검증·등록 대행**으로 전환한다.
CSP별 신원 증명/인벤토리·허용 Role·환경 검증, Foreman 등록, 부분 실패 재시도·중복 방지·삭제 정리를
구현하고 Foreman 자격증명은 관리 측에만 둔다. 지금은 TODO이며 별도 AWS 리소스를 만들지 않는다.

CA 고도화는 먼저 Lambda가 검증한 등록 정보에 따라 기존 Puppet CA API로 CSR 승인·폐기를 대행하는
방향을 검토한다. API Gateway/Lambda는 자체로 CA 키·발급 상태·CRL·갱신을 제공하지 않는다.
CA 발급자 자체를 다른 서비스로 교체하려면 별도 서명/상태 저장 기반과 Puppet CA 프로토콜 호환,
Agent mTLS·신뢰 체인·갱신·폐기·기존 인증서 이전을 검증한 뒤 결정한다. HTTP JWT 인증을 추가했다고
Agent 인증서가 없어지거나 일반 NLB 8140 통신을 그대로 API Gateway로 옮길 수 있다고 가정하지 않는다.
Autoscaling도 고도화로 보류한다.

## 후속 고도화: 전용 CA 서버와 전환 자동화

전용 CA 서버는 1~3단계 구축의 선행 조건으로 추가하지 않는다. 먼저 관리 서버 공동 배치로 검증하고 추후 CA만 분리한다.
같은 CA 신원·전체 상태·공통 DNS:28140을 유지하면서 CA TG 대상만 전용 서버:8140으로 이전한다.
선택한 공유 관리 서버 leaf 신원과 SAN을 유지하고 Smart Proxy의 CA/Puppet API·환경/클래스 연동도 다시 검증한다.

SSM 없이 외부 운영 서버/Runner의 SSH + EC2/ELB API로 전환을 자동화한다. 접근 가능 여부는 확인됐지만 실제 실행기·EFS·대상 ID·권한·리허설은 미확정이다.
처음에는 운영자가 실행하고, 이후 장애 감지와 연결한다. 상세 절차와 구현 경계는 [장애 대응](../operations/FAILURE_RUNBOOK.md)을 단일 기준으로 사용한다.

## PostgreSQL 버전과 RDS 이전 기준

버전 기준은 [공통 version.json](../../bootstrap/config/version.json)의 server.postgresql-server=`16.16-1.module+el9.9.0+40523+330be0f8` 및 database 항목이다. 최초 로컬 DB와 서울 리전의 이전 대상 Aurora PostgreSQL Serverless v2의 major를16으로 유지한다.
로컬 PostgreSQL16.16은 사용자가 확인한 Rocky el9.9.0 모듈 RPM의 전체 VERSION-RELEASE로 고정했다. 대상 Rocky 세부 버전·의존성·원본 module metadata를 확인한다. 보안 수정이 반영된 승인16.x를 준비하고 실제 설치 버전을 기록한다. 내부 repo만 사용하려면 공통 파일에 정확한 전체 RPM 버전을 먼저 고정한다.
Aurora는 RPM release를 사용하지 않는다. 이전 시 서울 리전에서 db.serverless로 생성 가능한 16.x minor와 원본의 논리 이전 호환성을 확인하고 pg_dump/pg_restore·extension·locale/collation·권한·TLS·실제 복원을 검증한다. major 업그레이드와 DB 이전은 분리한다.
서울 리전에서 engine과 db.serverless class를 함께 지정해 실제 생성 후보를 조회하는 예시는 다음과 같다. 현재 저장소가 특정 리전의 최신 minor 제공을 확인했다는 의미는 아니다.

```sh
aws rds describe-orderable-db-instance-options \
  --region ap-northeast-2 \
  --engine aurora-postgresql \
  --db-instance-class db.serverless \
  --query "OrderableDBInstanceOptions[?starts_with(EngineVersion, '16.')].EngineVersion" \
  --output json | jq -r 'unique[]'
```

선택한 minor는 version.json의 database.rds_minor에 기록한다. 현재 null은 향후 리전·이전 시점 확정용이며 지원 버전이라고 추정하지 않는다. DB 백업·검증된 이전/복구 절차는 위 2단계를 따른다.

## PostgreSQL16 보안 수정 minor 선택 기록

공식 PostgreSQL Git 태그 REL_16_16과 릴리스 노트(공개일2026-11-12)를 2027-01-02 확인해 **로컬 minor 및 Aurora 희망 목표를16.16**으로 정했다.
공개된 보안 수정 반영 기준이며 미공개/후속 취약점이 없다는 보장은 아니다. Rocky 공급자 RPM/errata와 Aurora 제공 릴리스는 별도 검증한다.
공통 version.json의 rds_target_minor=16.16은 계획값이다. 서울에서의 db.serverless 실제 가용 결과를 아직 조회하지 못했으므로 rds_minor=null, rds_version_verified=false를 유지한다. 공식 RPM 링크는 사용자가 확인했지만 서명·의존성·실제 설치는 미검증이므로 local_rpm_verified도false다.
현재16.16을 제공하지 않는 저장소/리전이면 자동으로 더 낮은 버전을 선택하지 않는다. 공급자 보안 수정·패키지 제공·Foreman 연동/복원 시험을 확인한 뒤 이전 시점을 정한다.
근거: [공식 PostgreSQL16.16 릴리스 노트](https://github.com/postgres/postgres/blob/REL_16_16/doc/src/sgml/release-16.sgml).
