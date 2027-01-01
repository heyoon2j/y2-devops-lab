# 장애 대응

[운영·관리 안내](README.md)에서 이 문서의 작업 위치를 확인한다.

상태: 현재 합의한 배치를 기준으로 작성한 운영 절차 초안. 실제 장애 전환·복원 시험 전이다.
개발/운영별 실측 정보와 RTO/RPO를 채우고 리허설한 뒤 실행 절차로 확정한다.
문서 작성 과정에서 서버·DNS·CA·S3는 변경하지 않았다.

## 확정한 운영 방향과 수동 전환 순서

- 지금은 Server1에 Foreman·Compiler·CA를 공동 배치한다. Server2 도입 후에는 CA1만 활성, CA2는 비활성 Standby로 둔다. 전용 CA 서버는 추후 분리한다.
- EFS Regional에 전체 CA 상태를 두는 구성을 검증 대상으로 삼는다. **아직 EFS 마운트·Standby·전환 스크립트는 구현하지 않았다.** 초기 단일 서버 단계는 서버 밖 백업과 복원 시험부터 준비한다.
- EFS는 CA 다중 쓰기를 조정하거나 백업을 대신하지 않는다. 공유 대상은 실제 cadir와 승인한 관리 서버 공통 leaf 자료다. 전체 ssldir의 동시 쓰기는 별도로 피하고 자료별 접근·소유권을 검증한다.

| 순서 | 운영자 작업 위치 | 수행할 작업 |
| --- | --- | --- |
| 1 | EC2 API 또는 콘솔 | 기존 CA를 중지·격리하고 재기동 차단을 확인한다. 이미 죽어 보여도 fencing 확인은 생략하지 않는다. 공동 배치 EC2 중지는 Foreman/Compiler 및 로컬 DB도 중단시킨다. |
| 2 | CA2에 SSH | 사전 배포할 활성화 스크립트로 EFS·기존 CA 상태·자신의 서버 인증서 확인 → CA 활성화 → puppetserver 재시작 → CA2 직접8140 API 검증까지 수행한다. |
| 3 | 2번 스크립트 안 | 검증 성공/실패를 종료 코드로 반환한다. 별도 수동 검증 단계로 나누지 않으며 실패하면 TG를 바꾸지 않는다. |
| 4 | ELB API 또는 콘솔 | CA 전용 TG만 CA2:8140으로 전환하고 공통DNS:28140·Foreman Proxy·시험 Agent 경로를 확인한다. |

같은 NLB 안의 전환에서는 DNS·Agent 설정·일반 Compiler TG를 바꾸지 않는다. CA TG에는 활성 CA 한 대만 등록한다.
두 CA를 켜 놓고 100:0으로 분배하는 방식은 사용하지 않는다. SSH·AWS API는 사용 가능하며 SSM은 사용하지 않는다.
자동 실행은 아래 [외부 Runner 설계](#efs-공유-ca-전환-자동화-설계)의 후속 구현으로 분리한다.

## 단계별 장애 판별과 공통 대응

최신 구축 순서는 개발·운영 각각 ① LB+Server1+로컬 DB ② 로컬 DB→RDS ③ Server2 추가/CA 포함
이중화다. [단계별 계획](../installation/PHASED_ROLLOUT.md)을 따른다. 개발 장애 복구에 운영 DB/CA를 섞지 않는다.

| 장애 | 1단계/2단계 | 3단계 | 우선 대응 |
| --- | --- | --- | --- |
| Server1 중단 | 유일한 백엔드 중단. 1단계는 DB도 영향 | 정상 Server2로 일반 요청 처리, CA는 별도 복구 | NLB TG·EC2·디스크·서비스·DB 확인, CA fencing |
| NLB/네트워크/DNS | 대상이 정상이어도 접속 불가 | 두 서버여도 경로 장애 영향 | listener/TG·SG·routing·DNS·TLS와 동일 대상 hairpin 구분 |
| 로컬 DB 장애 | Foreman 등록/ENC/Report 중단 | 로컬 DB 사용 안 함 | 디스크·서비스·DB 로그 확인, 일관된 백업과 비밀값으로 복구 |
| RDS 장애 | 2단계 Foreman 기능 영향 | 같은 환경의 두 Foreman에 영향 | RDS 상태/이벤트·접속/TLS·Multi-AZ 전환 확인 |
| Compiler/코드 오류 | 최신 Catalog 생성 실패 | 공통 코드 오류면 두 서버 모두 실패 | 오류 Report·서버 로그·commit 확인, 검증된 이전 코드로 복귀 |
| 인증서/CA/CRL 오류 | 최초 발급과 기존 통신 영향을 분리 | 유효한 신뢰/CRL 없으면 정상 Server2도 실패 | 만료·DNS SAN·체인·폐기 상태 구분, 아래 CA 상세 절차 |
| API 등록 인증 실패 | user-data 등록 실패 | 동일 | PAT 만료/폐기·계정 권한·비밀 조회·CA 신뢰 확인, 토큰 출력 금지 |

1. 영향 환경·시각·호스트와 변경 이력을 기록하고 배포·신규 등록의 추가 변경을 잠시 멈춘다.
2. DNS→NLB/TG→서버 서비스→DB/인증→코드 순으로 원인을 나눈다. 무작정 재설치/CA 초기화하지 않는다.
3. DB 복구는 RDS에 새 쓰기 전/후의 경계를 지킨다. 옛 로컬 DB로 단순 복귀하지 않는다.
4. 코드 복귀는 두 Compiler에 같은 검증 commit을 사용한다. Puppet 코드 rollback이 이미 적용한
   노드 설정을 자동 원복하는 것은 아니므로 필요 시 복구 Catalog를 별도로 적용한다.
5. 복구 후 웹/API·ENC·대표 Agent의 첫/두 번째 적용·최신 Facts/Report·등록·모니터링을 검증한다.
6. 장애 원인·상태 손실·실제 복구 시간을 기록하고 백업과 재발 방지 항목을 갱신한다.

DB 이전/복구 경계는 [단계별 계획](../installation/PHASED_ROLLOUT.md), LB 세부 조건은 [LB 설계](../architecture/LB_AND_SCALING.md)를
따른다. 실제 DB 복원·AWS 조작 명령은 환경 정보와 복원 리허설을 준비한 뒤 작성한다.

## 웹/API·내부 서비스 TLS 장애 구분

- LB 443 장애: ACM ARN·만료/SAN·listener TLS 정책·TCP target 80/health·SG를 확인한다.
- backend 장애: 서버 내부용 cert/key/CA·host_fqdn SAN·443/8443 listener와 서비스 허용 목록을 확인한다.
- ENC/Facts/Report만 실패하면 서비스 URL이 https://foreman_service_fqdn:7443인지, TCP TG가 443으로 전달하며 client IP preservation이 꺼졌는지 확인한다.
- Catalog 통신 장애는 NLB8140의 Compiler TG를, CSR/발급 장애는 NLB28140의 CA TG를 확인한다. 각 구간의 TCP passthrough·내장 CA 지문/만료/CRL·CA Active를 구분한다.
- ACM 갱신, backend PKI 갱신, Agent 내장 CA 갱신은 별도 절차다. 인증 자료를 서로 덮어쓰지 않는다.

[구간별 신뢰·인증서 소유](../architecture/ACM_AND_BACKEND_TLS.md)를 따른다. LB health 통과만으로 인증 연동 정상이라고 판단하지 않는다.

## 포트 분리 후 장애 예시

1·2단계는 대상 서버 한 대라 NLB가 있어도 앱 장애를 다른 서버로 전환할 수 없다.
1단계 전체 장애는 로컬 DB/CA까지 복구하고, 2단계는 RDS가 살아 있어도 관리 서버를 복구해야 한다.

3단계에서 Foreman1만 장애이고 Puppet1이 정상이면 Foreman 웹/서비스 TG가 Foreman1을 제외한 뒤
Puppet1의 새 7443 연결이 Foreman2를 사용한다. 두 Foreman이 같은 RDS·정책·신뢰 체계를 사용해야 한다.
Puppet1만 장애이면 8140 TG에서만 제외하고 정상 Foreman1은 443/7443 대상에 남길 수 있다.
Server1 전체 장애이면 정상 Foreman2/Puppet2가 신규 연결을 받고, Server1의 CA 발급/갱신은 상태 승계 전까지 중단된다.
기존 노드의 유효 인증서/CRL은 유지하되 만료·폐기 정보 확인 없이 무기한 정상이라고 판단하지 않는다.

앱/DB readiness가 준비돼야 Foreman만 죽은 경우를 감지할 수 있다. 요청 도중 장애는 재연결/다음 실행까지 실패할 수 있다.
모든 대상 unhealthy 시 NLB fail-open이 가능하며 공통 RDS 장애는 NLB가 복구하지 않는다.
실제 대상 제외·기존 연결·CA 전환은 [7443 설계의 장애 예시](../architecture/ACM_AND_BACKEND_TLS.md#장애-예시) 조건으로 리허설한다.

## CA 장애 상세 절차

이하 CA 상태 승계는 전체 장애 대응 중 CA 영역의 절차다.

## 적용 범위와 현재 구현의 차이

이 절차는 **OpenVox 내장 CA를 서버 1에서만 실행하고, 장애 시 같은 CA 상태를 서버 2로 수동 승계**하는
구성을 대상으로 한다. Foreman 웹/API는 NLB ACM → HTTP backend 80, 서버간 Foreman 연동은 NLB TCP 7443이며 Agent 내장 CA와 구분한다.
개발/운영 CA는 각각 독립적이며 개발 CA 상태를 운영에 복원하지 않는다.

현재 bootstrap은 Server1의 명시적 ca-init와 내장 CA 설정을 지원한다. 실제 설치 검증과
백업·복구 자동화 및 Server2/Standby 설정은 아직 구현/검증 전이다. 초기화 단계를 장애 복구에 사용하지 않는다.
전환 전에 설정·인증서·CA 신뢰·Smart Proxy Puppet CA 연동을 별도 검증한다.
이 문서는 자동 CA 이중화나 무중단 발급을 보장하지 않는다.

## 배치와 영향

| 경로 | 평상시 | 서버 1 장애 시 |
| --- | --- | --- |
| foreman.zootopia.test.internal:443 | NLB → Foreman 1/2 | 정상 서버 2 사용. 공용 DB 등 의존성 정상 전제 |
| foreman.zootopia.test.internal:8140 | NLB → Compiler 1/2 | 기존 Agent는 서버 2로 Catalog/Facts/Report 처리 |
| foreman.zootopia.test.internal:28140 | NLB CA TG → 활성 CA1:8140 | CA 승계 검증 후 CA TG를 CA2:8140으로 전환 |

위 도메인은 예시다. 운영은 별도의 운영용 도메인을 사용한다.
CA는 Compiler NLB의 일반 풀에 넣지 않는다. DNS만 바꿔서는 CA 상태·서비스·인증서가 복구되지 않는다.
CA 중단 중 신규 인증서 발급·승인·갱신·폐기는 중단된다. 유효한 인증서로 기존 Catalog 통신을
지속하려면 Foreman/DB·코드·Server TLS·CRL 등의 의존성이 정상이어야 한다.
CA 전용 TG 대상만 바꾸며 Agent의 server/ca_server/ca_port=28140 설정과 공통 DNS는 유지한다.

개발·운영 1단계는 각각 LB + Server1 + 로컬 DB다. LB가 있어도 정상 백엔드가 없으면 서비스할 수 없다. 이 서버가 중단되면 전체 기능이 중단되므로
대체 서버에 DB·Foreman 설정/비밀값·코드·인증 자료까지 복구해야 한다. CA만 복구해서 완료로 보지 않는다.
이하 서버 2 승계는 공용 RDS와 검증된 Compiler 2가 있는 3단계(2대 구성)의 절차다.

## 장애 전에 준비할 정보

| 항목 | 환경별 기록할 값 |
| --- | --- |
| 장애 대응 담당·변경 기록 위치 | 미정 |
| 서버 1/2의 인스턴스 ID·AZ·관리 주소 | 미정 |
| Foreman/Puppet/CA 도메인·DNS zone·기존 레코드·TTL | 개발 공통 foreman.zootopia.test.internal, CA port28140. zone·TTL은 별도 확인 |
| CA 서버 2 전환 시 도메인을 수용하는 서버 인증서 SAN | 실측 필요 |
| OpenVox Server/Agent 전체 패키지 revision·설정 버전 | 실측 필요 |
| cadir / ssldir / 서비스 사용자·그룹·권한 | 설치 후 확인 |
| 백업 저장소·객체 버전·KMS 키·복구 IAM 권한 | 미정 |
| 마지막 정상 백업 시각·무결성 기록·발급/폐기 변경 기록 | 미정 |
| 허용 복구 시간(RTO)·상태 손실(RPO) | 미정. 일일 백업을 RPO=0으로 보지 않음 |
| 승인된 검증 노드·새 certname·시험 폐기 대상 | 미정 |

두 관리 서버는 같은 leaf certname·인증서·개인키를 사용한다. 같은 CA를 신뢰하며 공유 인증서 SAN에는 공통 서비스 이름과 두 실제 호스트 FQDN이 필요하다. Foreman/Proxy의 허용 목록도 확인한다.
서버 2가 원래 Compiler로 동작할 때 CA 기능은 비활성이다. EFS 설계를 도입하면 CA 승계 대상만 제한된 권한으로 CA 저장소에 접근하며, 일반 Compiler 전체에 CA 개인키를 배포하지 않는다.
복원 권한은 장애 복구 담당 경로로 제한한다.

## 백업 기준

실제 cadir 전체를 일관된 시점으로 보존한다. 기본 경로는 /etc/puppetlabs/puppetserver/ca/다.
CA 키·인증서뿐 아니라 중간/루트 CA 자료, serial·inventory, signed/·requests/, CRL 및
infra_* 등 실제 존재하는 상태를 모두 포함한다. 파일 목록을 임의 축소하지 않는다.

- 일일 백업과 발급·갱신·폐기 등 상태 변경 후 백업을 계획한다. 자동 갱신도 상태 변경이다.
- 백업 중 상태 변경을 배제하거나 일관성을 확인한다. 단순 실행 중 디렉터리 복사만으로 성공 판정하지 않는다.
- CA 설정·패키지 버전·서버별 SSL 자료도 복구용으로 별도 보존하되 서버 간 덮어쓰기 대상과 구분한다.
- S3를 사용하면 전용 비공개 버킷, Public Access Block, SSE-KMS, 버전 관리와 최소 IAM 권한을 적용한다.
  읽기/복호화와 쓰기/삭제 권한을 분리하고 KMS 키 접근도 제한한다. 실제 S3 구성은 후속 작업이다.
- 백업 객체의 시각·버전·해시와 원래 소유권/권한을 기록하고 다른 호스트에서 복구 시험한다.
- CA 상태는 Foreman RDS에 들어 있지 않다. DB 백업으로 CA 상태가 복구되지 않는다.

## 1. 장애 판별과 이중 실행 차단

1. CA 경로 문제인지 서버 전체·네트워크·DNS·TLS·시간 문제인지 구분한다. Foreman/Puppet NLB의
   정상 서버 2 동작도 별도로 확인한다. 신규 발급과 갱신 작업을 일시 중지한다.
2. 장애 시각·기존 CA 담당·DNS 값·마지막 상태 변경·마지막 백업을 기록한다.
3. **서버 1의 CA가 재실행되지 못하도록 먼저 차단한다(fencing).** 인스턴스 정지/격리, 자동 복구 및
   CA 자동 활성화 차단을 확인한다. 단순 ping 실패나 DNS 변경은 차단의 증거가 아니다.
4. 서버 1을 확실히 차단하지 못했다면 서버 2의 CA 발급을 활성화하지 않는다.
   같은 CA의 상태를 두 곳에서 동시에 변경하면 일련번호·폐기 기록이 갈라질 수 있다.

확인용 예시(실제 도메인·경로로 대체):

```sh
date -u
dig +noall +answer foreman.zootopia.test.internal
systemctl status puppetserver --no-pager
openssl x509 -in /etc/puppetlabs/puppetserver/ca/ca_crt.pem -noout -subject -issuer -dates -fingerprint -sha256
```

인증서 번들이면 위 openssl 출력은 첫 인증서만 확인한다. 체인 전체의 만료·발급 관계도 별도로 검증한다.
개인키 내용이나 인증 토큰을 장애 기록에 출력하지 않는다.

## 2. 복구 자료 선정과 상태 공백 확인

EFS가 정상이고 기존 CA 상태의 일관성·지문·권한을 확인했다면 같은 저장소를 승계하며 백업을 덮어쓰지 않는다.
아래 백업 선정 절차는 EFS 미도입, 저장소 손상·유실 또는 최신 상태를 사용할 수 없는 경우의 복구 경로다.
공유 저장소가 비어 있거나 마운트되지 않았으면 새 CA를 생성하지 말고 중단한다.

1. 같은 환경·같은 CA의 최신 일관된 백업을 선택하고 해시·복호화·무결성을 확인한다.
2. 서버 1의 최신 디스크를 안전하게 확보할 수 있으면 변경을 멈춘 상태의 최신 CA 자료와 대조한다.
3. CA 인증서 지문을 사전에 기록한 값과 비교하고 인증서/CA 키의 일치 및 전체 체인을 검증한다.
4. **백업 이후 발급·갱신·폐기 내역이 누락되었는지 확인한다.** 오래된 serial로 새 발급을 시작하면
   일련번호 재사용이 생길 수 있고, 백업 이후 폐기한 인증서가 다시 허용될 수 있다.
5. 공백이 있으면 최신 상태 확보 또는 공식 복구 절차에 따른 발급/폐기 이력 대조·재등록 계획을
   먼저 확정한다. serial을 추정해 수정하거나 signed/만 일부 복사해 최신 상태라고 판정하지 않는다.
   이력이 확인되지 않으면 발급 재개를 보류한다. 영향 노드·실제 RPO를 기록한다.
6. CA 키 분실·유출 또는 CA 만료 문제는 단순 서버 장애 승계와 구분한다. 지문/키가 다른 새 CA를
   자동 생성해 대체하지 않고 별도 CA 복구·교체 절차로 처리한다.

**신원 보존과 최신 상태 보존은 다르다.** 같은 CA 키라도 오래된 백업만으로 모든 발급 이력이 복구되지는 않는다.
과거 백업 복구 시 일괄 ca clean을 실행하지 않는다. 일련번호 재사용과 폐기가 충돌할 수 있으므로
[공식 CA 백업 복구 절차](https://docs.openvoxproject.org/openvox-server/latest/backup_restore.html)를 따른다.

## 3. 서버 2에 CA 복원·활성화

1. 서버 2의 현재 설정·서버 인증서·개인키·CA 비활성 상태를 별도로 백업한다.
2. 복원 중 Agent/설정 자동화가 CA를 초기화하거나 이전 설정을 되돌리지 못하도록 중지한다.
3. 정상 EFS를 승계할 때는 예상 filesystem/access point가 실제 cadir에 마운트됐는지 확인한다.
   백업 복구 경로일 때만 일관된 cadir 전체를 복원한다. 설치 버전에 맞는 소유권·권한·설정 경로를 확인한다.
   CA 상태가 아닌 서버 1의 ssldir 전체를 서버 2에 덮어쓰지 않는다. 서버 2의 실제 호스트 이름과 공유 leaf 신원을 구분한다.
4. 기존 CA 지문·키 일치·일련번호/발급 목록·최신 CRL·CRL 만료와 Server TLS의 CA 신뢰를 검증한다.
5. 검증한 설정 절차로 서버 2의 CA 기능을 활성화한다. **새 CA setup/키 생성은 실행하지 않는다.**
   Server1용 ca-init를 장애 복구에 사용하지 않는다. 최초 Server1용 configure도 검토 없이 재실행하지 않는다.
6. 같은 JVM의 CA 활성화에 puppetserver 재시작이 필요한 경우 계획된 중단으로 처리한다.
   서버 1이 이미 중단된 상태에서 서버 2까지 재시작하면 그동안 Catalog 통신도 중단될 수 있다.
7. CA TG 전환 전에 새 서버의 직접8140을 대상으로 CA 도메인의 SNI·SAN·신뢰 체인 및 실제 CA API 응답을
   검증한다. TCP 8140 연결 성공만으로 판정하지 않는다. 이 단계까지 일반 신규 발급은 계속 차단한다.

새 서버도 CA 인증서만 복사해 TLS 서버 인증서로 사용하는 것이 아니다. CA 인증서와 서버 인증서는 용도가 다르다.
Compiler 1/2의 CRL 배포·갱신 경로도 확인한다. CA 상태를 복원했다고 다른 Compiler의 CRL이
자동으로 최신화된다고 가정하지 않는다.

### CA2 활성화 스크립트에 반영할 설정

설치된 OpenVox Server 9의 `/etc/puppetlabs/puppetserver/services.d/ca.cfg`를 확인한다.
Standby에서는 enabled CA 서비스 줄을 비활성화하고 disabled CA 서비스를 활성화하며, 승격 시에는 반대로 전환한다.
다른 서비스 줄은 보존하고 다음 두 서비스가 동시에 활성화되지 않도록 검사한다.

```text
# Active에서 활성화할 서비스
puppetlabs.services.ca.certificate-authority-service/certificate-authority-service
# Standby에서 활성화할 서비스
puppetlabs.services.ca.certificate-authority-disabled-service/certificate-authority-disabled-service
```

설정 기준은 [OpenVox의 ca.cfg 서비스 정의](https://github.com/OpenVoxProject/openvox-server/blob/main/ezbake/config/services.d/ca.cfg)이며 설치한 9.2.0 패키지의 파일과 대조한다.
파일 수정 후 puppetserver를 재시작한다. 이 설정 파일만 복사해 실행하는 절차가 아니며 위의 fencing·마운트·상태 검증을 먼저 통과해야 한다.
기존 CA를 승계하므로 `puppetserver ca setup`이나 Server1용 ca-init를 실행하지 않는다.
설정 관리 원본에도 Active/Standby 역할을 남겨 재부팅·재적용 시 되돌아가지 않게 한다.
직접 검증은 CA2:8140으로 연결하되 실제 서비스 DNS의 SNI/SAN·신뢰·인증/인가를 확인한다. 공통DNS:28140은 TG 전환 전에는 CA1을 가리키므로 사전 검증에 사용하지 않는다.
실제 실행 스크립트는 EFS·인스턴스·TG 식별자와 승인 조건을 확정한 뒤 작성한다.

## 4. CA 타겟그룹 전환

1. NLB TCP28140 listener가 가리키는 CA TG·기존 활성 target·port8140·대상 AZ와 변경 시각을 기록한다.
2. 기존 CA가 차단됐고 새 CA 상태가 복구·검증됐는지 확인한다. 포트 health만으로 승격하지 않는다.
3. CA TG의 기존 대상을 제거하고 검증된 새 CA 서버:8140만 등록한다. drain/기존 연결도 확인하며 두 CA가 동시에 발급하지 않게 한다.
4. 공통 서비스 DNS·28140 listener·일반 Compiler TG는 유지한다. CA 클라이언트를 Compiler의 일반8140 listener로 보내지 않는다.
5. 각 CSP 대표 노드의 ca_server·ca_port=28140 및 CSR/발급·갱신·폐기 경로를 확인한다.
6. Foreman CA Smart Proxy 연결·Proxy의 puppet_url=https://공통DNS:28140·클래스/API 접근을 검증한다.
   호스트/Host Group의 Proxy 배치도 대조하며 Agent만 성공했다고 Foreman 승인 UI까지 성공으로 판단하지 않는다.

## 5. 복구 완료 검증

| 시험 | 완료 기준 |
| --- | --- |
| 기존 대표 노드 | 기존 인증서를 바꾸지 않고 Server 2를 통해 Catalog 적용. detailed exit code 0/2와 최신 Foreman Report 확인 |
| 새 시험 노드 | 고유 certname으로 CSR 요청·정책에 따른 승인·수령·첫 Catalog/Report 성공 |
| 갱신 | 갱신을 활성화한 경우 시험 노드의 실제 인증서/만료일 변경 확인. 명령 종료 코드만으로 판정하지 않음 |
| 폐기 | 격리한 폐기 시험 노드가 새 TLS 연결에서 차단되고 Compiler CRL에 반영됨. 운영 노드를 시험 폐기하지 않음 |
| Foreman API | PAT 신규 등록·중복 실패 확인, 관리 측에서 기존 호스트/중앙 Role·파라미터 확인 |
| CA 단일 실행 | 서버 2만 활성, 서버 1이 복귀해도 CA가 자동 시작되지 않음 |
| 상태 보존 | 승계 후 새 백업 완료, 누락 이력/영향 노드와 미해결 사항 기록 |

신규 등록 차단을 해제하고 장애 기록에 CA 담당·DNS·백업 객체 버전·지문·실제 중단 시간·RPO를 남긴다.
CA 발급·갱신·폐기를 감시하고 인증서/CA/CRL 만료 알림을 확인한다.

## 6. 실패 시 중단·복귀 기준

- CA TG 전환 전 실패: 일반 발급을 열지 않는다. 원인을 해결하고 재검증한다. 서버 1의 fencing은 유지한다.
- CA TG 전환 후 새 발급/폐기 전 실패: 상태 변경이 없음을 확인하고 최신 상태를 가진 검증된 CA로만 복귀한다.
- 서버 2에서 발급·갱신·폐기 후 실패: **옛 서버 1/백업으로 CA TG만 되돌리지 않는다.** 서버 2를 유일한
  최신 기준으로 보존하고 쓰기를 멈춘 뒤 최신 상태를 복귀 대상에 전달·검증한다.
- 어느 단계든 두 CA 동시 실행 가능성·상태 공백이 해결되지 않으면 발급을 중지하고 수동 조사한다.

서버 1이 복구돼도 CA는 비활성으로 유지한다. 자신의 서버 인증서·코드·CRL·Foreman 연결을 검증한 뒤
Compiler로 재편입할 수 있다. CA를 다시 서버 1로 옮길 필요는 없으며, 필요 시 별도 계획된 승계로 수행한다.
CA 담당 목록·TG 대상·백업 작업과 설정 관리가 새 담당 서버를 기준으로 동작하도록 갱신한다. 같은 NLB 전환에서는 DNS 레코드를 유지한다.

## 후속 구현과 리허설

- 내장 CA 배치·서비스 설정의 실서버 검증, 암호화 백업·무결성 확인·상태 변경 후 보존 자동화
- 복구 담당 IAM/KMS/DNS 권한, 서버 1 fencing 및 복귀 후 CA 비활성 보장
- 두 Compiler CRL 반영과 Foreman CA Proxy 재연결 검증
- 서버 1 중단, EFS 미마운트/손상, 백업 공백, TG 변경 실패, 서버 2 재시작, 발급 후 복귀 실패 시나리오 리허설
- 실제 RTO/RPO 확정. 일일 백업 기반 수동 복구를 자동 Active/Standby로 표현하지 않음

관련 설계: [인증서·HA](../architecture/HA_AND_CERTIFICATES.md), [단계별 구축](../installation/PHASED_ROLLOUT.md),
[LB·접속 경로](../architecture/LB_AND_SCALING.md), [아키텍처](../architecture/ARCHITECTURE_GUIDE.md).
근거: [OpenVox 백업·복구](https://docs.openvoxproject.org/openvox-server/latest/backup_restore.html),
[인증서 갱신·재발급](https://docs.openvoxproject.org/openvox-server/9.x/certificate_renewal.html),
[CRL 반영](https://docs.openvoxproject.org/openvox-server/latest/crl_refresh.html).

## 고도화 전략: API Gateway + Lambda 인증·CA 연계

직접 PAT 등록을 API Gateway + Lambda의 CSP 신원 검증/등록 대행으로 전환하는 항목은 TODO다.
추후 Foreman 등록과 CA CSR 승인·폐기를 관리 API로 연계하고 구성 요소별 실패 상태를 기록한다.
CA 발급자 자체 교체는 서명 키·발급 상태·CRL·갱신과 Puppet 프로토콜/기존 인증서 호환성을 검증한 뒤
결정한다. API Gateway/Lambda만으로 내장 CA의 모든 역할이 대체되지는 않는다.
장애 시 API Gateway·Lambda·비밀 저장소·CA 서비스의 상태와 재시도/멱등성도 별도 점검하도록 확장한다.

## EFS 공유 CA 전환 자동화 설계

이 절은 EFS 기반 단일 활성 CA를 도입할 때의 **구현 설계**다. 현재 저장소에는 EFS 마운트, Standby CA 설정, 실행 가능한 전환 스크립트 또는 AWS 리소스가 구현돼 있지 않다.
기존 로컬 CA 백업/복원 절차와 구분한다. EFS의 CA 저장소 적합성·권한·SELinux·쓰기 일관성과 실제 전환을 테스트 환경에서 검증한 뒤 적용한다.

### 실행 방식

**SSM은 사용하지 못하는 운영 조건이다.** 후보 방식은 CA1/CA2 밖의 기존 운영 서버 또는 배포 Runner에서 Shell/AWS CLI 또는 Go 전환 프로그램을 실행하는 구성이다.
사용자가 운영 서버의 CA1/CA2 SSH와 AWS EC2/ELB API 접근이 모두 가능함을 확인했다. 이 접근 방식을 기준으로 설계하되 실제 실행 위치·대상 ID·인증·권한·네트워크는 구현/배포 전에 검증한다.
1차는 운영자가 한 번 실행하면 순서대로 전환하도록 만들고, 복원·전환 리허설을 통과한 뒤 기존 모니터링의 장애 감지 트리거를 연결한다.
장애 감지 자체가 CA1 차단 성공을 대신하지 않는다. CA2의 TCP8140 health만으로 CA 활성화를 판정하지 않는다.

```text
운영자 실행 (검증 후 장애 감지 트리거 추가)
 → 전환 동시 실행 방지·현재 CA/TG 확인
 → CA1 EC2 중지 및 stopped 확인
 → CA2 EFS·기존 CA 상태·자신의 서버 인증서 확인
 → CA2의 CA 활성화 설정 반영·puppetserver 재시작
 → CA2 직접8140에서 CA API/신뢰·Proxy 접근 검증
 → NLB28140의 CA TG 대상을 CA2:8140으로 전환
 → 최종 발급/기존 Agent 경로 검증·활성 역할 기록·실행 결과 통지
```

### 단계별 실행 위치와 실패 처리

| 단계 | 실행 위치·기능 | 필수 확인·실패 처리 |
| --- | --- | --- |
| 중복 방지 | 단일 Runner의 동시 실행 제어·실행 ID·활성 CA 상태 | 동시 실행/이미 전환된 실행을 거부. 여러 실행기를 도입하면 공통 잠금을 별도로 설계하며 실패 후 잠금 해제도 검토 절차로 처리 |
| 기존 CA 차단 | Runner에서 EC2 StopInstances/DescribeInstances API 호출 | CA1이 stopped임을 AWS 제어면에서 확인. 중지 요청 실패/상태 불명/권한 오류이면 승격 중단. NLB 제외나 ping 실패만으로 대체하지 않음 |
| EFS·CA 확인 | Runner→CA2 SSH로 사전 배포한 Shell 검증 | 예상 EFS filesystem/access point가 실제 CA 경로에 마운트됐는지 확인. 키·발급 기록·CRL·기존 CA 지문·권한·노드 인증서/SAN 확인. 빈 로컬 경로/잘못된 EFS/상태 손상은 중단 |
| CA 활성화 | Runner→CA2 SSH로 활성 역할 설정·ca.cfg 반영 및 puppetserver 재시작 | disabled CA 서비스를 enabled CA 서비스로 바꾸되 다른 서비스 줄 보존. CA setup은 실행하지 않음. 설정 원본·재부팅·재적용에서도 역할이 유지되게 구현 |
| 직접 검증 | CA2의 실제 호스트:8140 | TG 변경 전 CA API가 기존 CA로 정상 동작하고 필요한 인증/인가가 되는지 확인. 이때 공통DNS:28140은 아직 CA1을 향하므로 사전 검증에 사용하지 않음 |
| TG 전환 | Runner에서 ELBv2 DeregisterTargets/RegisterTargets/DescribeTargetHealth API 호출 | 대상 ARN과 listener28140의 연결을 확인한 후 기존 CA 대상 제거·CA2:8140 등록. 기존 연결/drain 상태도 확인. 일반 Compiler8140 TG·DNS·리스너는 유지 |
| 완료 검증 | NLB28140·Foreman Proxy·시험 노드 | 활성 CA 한 대·동일 CA 지문·CA API/CSR·기존 Agent 경로 확인. 새 노드 시험이 필요하면 실제 시험 노드와 승인 정책을 준비 |
| 완료 기록 | 중앙 활성 역할·실행 로그·알림 | 누가/언제/왜 전환했는지, 이전/새 target·검증·CA 지문 기록. 임의 명령이 아닌 사전 배포·버전 고정한 Shell 작업만 실행 |

CA2 시작/검증/TG 변경에 실패하더라도 이전 CA를 자동 재활성화하지 않는다. 두 CA 동시 실행을 막은 상태로 중단하고 실패 단계·로그·알림을 남긴다.
Failback은 별도 검증된 역방향 절차로 수행한다. 이전 Primary가 복귀했다고 자동으로 원복하지 않는다.
CA와 Compiler가 같은 puppetserver 프로세스면 CA 활성화를 위한 재시작이 Compiler에도 영향을 준다.
CA 전환은 Foreman·로컬 DB 복구를 자동으로 수행하지 않는다. 현재 1단계 Server1+로컬 DB의 전체 장애는 별도 복구가 필요하다.

### 구현 전에 준비할 입력·접근

- AWS 리전, CA1/CA2 인스턴스 ID, CA 전용 target group ARN과 NLB28140 listener ARN
- EFS filesystem/access point ID·실제 마운트 경로, 승인 CA 지문, 관리 서버의 공유 certname·실제 두 host_fqdn과 공통 서비스 DNS SAN
- 단일 실행 Runner의 위치·운영 책임·동시 실행 제어. CA1/CA2 장애 때도 사용할 수 있는 실행 위치
- Runner→CA2의 제한된 운영망 SSH 경로·승인 host key·허용 명령에 대한 sudo 권한. SSH host key·접속 계정·sudo 범위를 실제 노드에서 검증
- Runner→AWS EC2/ELB API 경로와 해당 인스턴스 중지·상태 조회·해당 CA TG 관리에 한정한 IAM 권한. 장기 키를 코드에 넣지 않음
- SSH 또는 AWS API가 허용되지 않으면, 허용된 원격 명령/가상화 fencing 채널을 먼저 정해야 함. ping/TG 제외를 fencing으로 대체하지 않음
- Standby CA 비활성 설정과 자동 신규 CA 생성을 막는 마운트 의존성·상태 검사
- EFS 외부 백업과 리전 DR 계획, 중단 시간·기록 손실 목표 및 시험/롤백 절차

구현 후보는 중앙 Runner의 Shell+AWS CLI 또는 Go 단일 실행 파일과 노드의 제한된 Shell helper다. 대상 노드에 Python 런타임 관리를 추가하지 않는다.
SSH와 AWS API 접근 가능 여부는 확인됐으며, 실제 실행 위치·대상 입력·검증 조건을 확정한 뒤 실행 가능한 스크립트를 작성한다. CA1에 SSH가 되지 않아도 EC2 제어 API로 차단을 확인할 수 있어야 한다.
CA2 SSH 성공이나 NLB TCP health만으로 인증서 발급·갱신·폐기·CRL·기존 통신의 실제 성공을 대체하지 않는다.
이 방식도 CA2 활성화·EFS 호환성을 자동으로 보장하지 않는다. 현재는 설계 문서만 있으며 AWS/서버 설정은 변경하지 않았다.

## 추후 전용 CA 서버 분리

현재는 관리 서버 공동 배치를 유지한다. 전용 CA 서버는 후속 고도화로 두며 지금 설치 조건에 추가하지 않는다.
전용 서버에도 OpenVox Server의 CA 기능을 설치하되 Foreman 웹/DB를 함께 설치할 필요는 없다. 별도 CA 서버 역시 단일 Active 원칙과 백업·전환 절차가 필요하다.

1. 새 CA 서버에 검증한 버전·CA 설정·고유 certname/개인키와 공통 서비스 DNS SAN을 가진 서버 인증서를 준비한다. 기존 CA가 살아 있을 때 새 서버 신원을 준비한다.
2. EFS를 도입했다면 같은 CA 상태 저장소를 승계하고, 아니면 기존 CA 전체 상태를 쓰기 중지 후 일관되게 이전한다. 새 CA를 초기화하지 않는다.
3. 기존 Active를 차단하고 새 서버에서 CA 활성화·재시작·직접 API/신뢰 검증을 수행한다.
4. CA TG 대상만 새 CA 서버:8140으로 전환하고 NLB28140 경로를 검증한다. 일반 Compiler8140 TG는 기존 관리 서버를 유지한다.
5. Foreman Smart Proxy의 CA 기능·승인/폐기와 Puppet API·환경/클래스 조회를 별도로 검증한다. 현재 puppet_url은 CA/Puppet API에서 함께 사용하므로 TG 변경만으로 모든 연동이 완료된다고 가정하지 않는다.
6. 이전 관리 서버의 CA는 비활성으로 유지하고 새 담당·백업·권한·장애 대응 기록을 갱신한다.

같은 CA 신원·최신 상태·신뢰 체인·endpoint/SAN을 유지하면 기존 Agent 인증서를 재발급하거나 server/ca_server/ca_port를 변경할 필요가 없다.
CA 자체를 교체하는 작업은 이 서버 이전과 다른 절차다. 리전 전체 DR은 EFS Regional만으로 해결되지 않으므로 별도 리전의 상태 복구·fencing·NLB와 DNS 전환을 준비한다.
