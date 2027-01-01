# 운영·관리 안내

**설치가 끝난 뒤에는 이 문서에서 시작한다.** 최초 구축·반입 파일·버전은 [설치 시작 안내](../../bootstrap/README.md)를 따른다.
현재 운영 절차는 문서화한 기준이다. 실제 설치/반복 적용·백업/복원·HA 전환과 자동화가 완료됐다는 의미는 아니다.

## 작업별로 어디를 보는가

| 운영 작업 | 기준 문서 |
| --- | --- |
| 리눅스 설정·로그·인증서·데이터 위치 | [서비스별 리눅스 경로](LINUX_PATHS.md) |
| 노드 신규 등록·user-data API | [등록 절차](../installation/USER_DATA_REGISTRATION.md) |
| Role·팀·환경 변경 | [Role](../policy/ROLES.md) · [중앙 파라미터 관계](../architecture/LOOKUP_AND_REGISTRATION.md) |
| 노드/Profile 관리 제외 | [관리 제어](../policy/MANAGEMENT_CONTROLS.md) · [Role 수명 주기](../policy/ROLE_LIFECYCLE.md) |
| Puppet 코드·설정값 변경 | [배포·지속 관리](DEPLOYMENT_MODEL.md) · [코드 구성](PUPPET_CODE.md) |
| Agent 주기·수동 실행 | [Agent 운영](AGENT_OPERATIONS.md) |
| 서비스 설정 반영·실패 | [서비스 변경 정책](../policy/SERVICE_CHANGE_POLICY.md) |
| 버전 기준·보안 업데이트 | [설치 버전 표](../../bootstrap/README.md#설치할-패키지)와 아래 업데이트 절차 |
| Java·런타임 교체 | [런타임 관리](../../bootstrap/REFERENCE.md#java와-런타임-관리) |
| CA 전환 자동화 설계 | [EFS·외부 Runner 전환 흐름](FAILURE_RUNBOOK.md#efs-공유-ca-전환-자동화-설계) — 설계 단계, 실행 코드 미구현 |
| 장애·CA 승계·복원 | [장애 대응](FAILURE_RUNBOOK.md) — 공동 배치 CA 수동 전환·EFS/백업 분기·추후 전용 CA 이전 |

## 설치에서 운영으로 넘어갈 조건

- 실제 설치한 전체 RPM/DEB 버전과 Java 공급자·전체 RPM 버전·경로, 배포한 코드 commit을 기록한다.
- 테스트 Agent가 등록·서명·첫 적용·Report를 완료하고 두 번째 적용은 무변경인지 확인한다.
- 정기 Agent 실행·분산을 활성화하고 실패 Report/미수신 노드를 확인할 담당자와 경로를 정한다.
- DB·CA·설정 백업의 목적지·보존 기간·복원 책임자와 복원 테스트 결과를 남긴다.
- Foreman/Proxy·HTTP80·7443·8140 경로를 각각 검증한다. 포트 health만으로 정상 처리하지 않는다.

## 정기 점검

| 시점 | 확인할 내용 |
| --- | --- |
| 일상 점검 | 최신 Report 시각·실패/변경/미수신 노드, CA 신규 요청, 앱/DB/디스크·메모리·로그, 백업 성공 |
| 변경 직후 | 적용 범위·재시작 영향, 변경 전후 Report, 무변경 재실행, 실패 노드와 사용자 영향 |
| 정기 보안 검토 | 제품·플러그인·OS/의존성·Java·Ruby 보안 공지, 인증서 만료·CRL 상태 |
| 주기적 복원 리허설 | DB·CA·설정·코드 복원, 복구 시간·누락 범위, CA 단일 활성과 타겟그룹 전환 |

주기·담당자·미수신 판정 시간·RPO/RTO·보존 기간은 운영 시작 전에 확정한다. Agent 주기 초안과 장애 알림은 별도다.
Puppet은 관리 상태를 복구하지만 실시간 서비스 생존 감시 도구를 대신하지 않는다. 이 저장소는 모니터링 자동 연동을 구현하지 않는다.

## 노드 등록·변경·삭제

신규 노드는 해당 OS/CPU Agent 번들 → 중앙 등록 → CSR 확인·서명 → 실제 적용·Report 순서로 확인한다.
등록 API 성공만으로 Agent 적용 완료로 처리하지 않는다. Ubuntu20은 아직 패키지 지원/설치 입력 검증이 필요하다.

Role·deploy_env·team·dr_site는 Foreman에서 중앙 변경한다. csp는 Hostgroup과 일치시킨다.
Facts는 실제 OS·CPU·GPU 등의 관측 정보이며 Role을 임의로 바꾸는 인증 근거로 삼지 않는다.
관리 제외는 승인된 범위에서 puppet_managed/Profile 정책을 사용한다. 제외가 이미 적용한 설정의 원상복구는 아니다.

삭제 시 인스턴스 종료뿐 아니라 Foreman 호스트와 CA 인증서 폐기/정리까지 계획한다.
자동 삭제 동기화는 아직 없으며, certname을 확인해 운영 중인 다른 노드의 인증서를 지우지 않는다.
차단이 필요하면 실제 revoke/CRL 반영과 재접속 거부를 검증한다. Foreman 레코드 삭제만으로 통신이 차단되는 것은 아니다.

## 설정·코드 변경

Git 변경 → Catalog/관련 테스트 → 개발 환경에 코드 배포 → 소수 Agent noop → 실제 적용 → Report·재실행 확인 → 운영 확대 순서다.
noop은 예상 결과이며 실제 적용 성공이 아니다. 실패 시 반복 실행만 하지 말고 설정 검증·권한·의존 서비스·로그를 확인한다.

```sh
/opt/puppetlabs/bin/puppet agent --test --noop --detailed-exitcodes
/opt/puppetlabs/bin/puppet agent --test --detailed-exitcodes
```

위 명령은 준비된 테스트 노드에서 순서대로 판단하며 실행한다. 정기 실행과 중복되지 않게 한다.
종료 코드 0은 무변경 성공, 2는 변경 성공, 4/6은 실패 포함이다.
Puppet이 소유한 파일을 수동/다른 도구로 바꾸면 다음 주기에 복원될 수 있다. 변경 의도는 data/Profile/중앙 정책에 반영한다.
여러 Compiler로 확대하면 같은 환경에 동일 commit을 배포한다. 현재 코드 배포 자동화는 완료되지 않았다.

## 버전 업데이트

1. 보안 공지·지원 기간과 실제 설치 버전/공급자 릴리스를 대조하고 제품·플러그인·런타임 호환성을 확인한다.
2. 새 패키지·전체 의존성·키·해시·출처 manifest를 이전 번들과 분리해 준비한다.
3. 개발에서 DNF 트랜잭션·서비스 기동·Foreman/Proxy·CA·Agent Catalog/Report를 검증한다.
4. 운영 DB·설정·CA 상태를 일관성 있게 백업하고 복원 가능성과 점검 시간을 확인한다.
5. 검증한 동일 버전 조합으로 운영을 업데이트한다. 필요한 installer/DB migration·서비스 재시작은 해당 버전 공식 절차를 따른다.
6. 실제 프로세스의 버전/경로·Report·백업을 확인하고 버전 기록과 기준 문서를 갱신한다.

Java는 새 RPM·의존성 반입 → 개발 검증 → DNF 업데이트 → JAVA_BIN 재확인 → OpenVox 재시작 순서다. RPM 업데이트만으로 실행 중 JVM이 교체되지는 않는다.
Foreman/플러그인 업데이트에 DB 변경이 포함되면 RPM downgrade나 Java 실행 경로 롤백만으로 복구되지 않을 수 있다.
Ruby/Rails·Agent 내장 Ruby는 임의 gem update나 파일 덮어쓰기 대신 검증한 제품/OS 패키지 조합으로 교체한다.
단일 Server1 단계의 관리 서비스 재시작/장애에는 대체 대상이 없다. Agent 실패·캐시 동작과 변경 지연을 고려해 작업한다.

## 백업·복구

| 대상 | 보존할 것 |
| --- | --- |
| Foreman DB | 로컬 PostgreSQL 또는 이후 RDS의 일관된 백업과 복원에 필요한 역할·권한 |
| CA | 서명용 키·인증서·CRL·serial·inventory·signed/requests 등 전체 상태와 신뢰 자료 |
| 관리 서버 설정 | installer answers·비밀값·Foreman/Proxy/Puppet 설정·서비스 PKI·JAVA_BIN |
| 코드·버전 | Git commit·환경별 코드·Hiera·반입 번들 manifest·Java 빌드/경로 |

일 단위 백업을 기본 후보로 두고 **CA 발급·폐기 변경 후와 제품/DB 변경 전** 추가 백업을 고려한다.
최종 주기는 허용 가능한 CA/DB 데이터 손실 범위(RPO)로 결정한다. CA 상태는 기록이 서로 어긋나지 않게 백업한다.
실행 중 파일을 무작정 복사하지 말고 발급 작업 통제/일관된 스냅샷 등 검증한 방법을 사용한다.
개인키·비밀값은 암호화·최소 권한으로 서버 외부에 보관하고 Git에 넣지 않는다. 백업 성공만으로 복원 성공을 가정하지 않는다.
CA 장애에서 새 CA를 생성해 기존 상태를 대체하지 않는다. 기존 상태 복원·fencing·CA 타겟그룹/CRL 전환은 장애 대응 문서를 따른다.

## 아직 수동이거나 미검증인 항목

초기 CA 승인·노드 삭제/폐기, 정기 실행 활성화·코드 배포, 패키지/Java 업데이트, 백업/복원 리허설,
앱/DB·Compiler readiness, RDS 이전·Server2/CA 승계는 실제 환경 검증 또는 추가 자동화가 필요하다.
기존 서버 최초 설치용 bootstrap을 주기적으로 재실행하는 방식으로 운영하지 않는다.

반입 패키지 교체 시에는 `bootstrap/packages/rpm/`와 검증 기록을 갱신하고 metadata를 다시 준비한다. `bootstrap/server/repo.sh`의 plan·서명 검증을 다시 거친다. 실제 업그레이드는 백업·정확한 버전 핀·변경 절차에 따라 진행하며 최초 CA 초기화나 DB 초기화를 반복하지 않는다.

## 현재 CA 운영 결정

현재는 관리 서버에 CA를 공동 배치한다. Server2 도입 후에도 CA는 한 대만 활성화한다. EFS 상태 공유는 검증 후 적용하며 백업을 대신하지 않는다.
수동 전환은 기존 CA 차단 → CA2 SSH 스크립트의 활성화·직접 검증 → API/콘솔 CA TG 변경 순서다. 같은 NLB 전환에서는 DNS·Agent 설정을 유지한다.
전용 CA 서버 분리와 SSM 없는 SSH·AWS API 자동화는 후속 과제이며 실제 실행 코드는 미구현이다. 상세 절차는 [장애 대응](FAILURE_RUNBOOK.md) 한 곳에서 관리한다.
