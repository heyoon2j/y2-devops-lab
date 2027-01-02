# 설치 상세 참고

관리 서버는 [설치 시작 안내](README.md), 전체 배치는 [디렉터리 안내](../docs/DIRECTORY_GUIDE.md), 설치 후에는 [운영 안내](../docs/operations/README.md)를 따른다.
설치기는 외부 제품 저장소를 등록하거나 패키지·공개키를 다운로드하지 않는다. 기본 실행은 계획 출력이며 --apply에서만 변경한다.

## 구성과 런타임

관리 서버는 Rocky 9 x86_64, 대상 Agent는 Ubuntu 22/24/26·Rocky 8/9·AL2/2023의 x86_64/aarch64 입력을 처리한다.
Ubuntu20은 다운로드/버전 지원 확인 TODO이며 설치기에 아직 허용하지 않는다. 입력 처리와 실제 제품 설치·통합 검증은 별개다.
Python은 추가하지 않는다. 설치 준비는 Bash·jq·GPG·SHA256·RPM/DNF 또는 dpkg/APT를 사용하며, config/CA는 OpenVox 내장 Ruby를 사용한다.
Bash·jq 등 초기 도구는 이미지/승인 OS 패키지로 먼저 준비한다. 관리 서버 Java 설치와 JAVA_BIN 지정은 수동 단계다.

## 입력 준비

config/server/server_active.json과 config/agent/<플랫폼>.json이 직접 편집하는 입력 원본이다. 별도 .tmpl 파일 없이 실행기가 JSON 값과 기본 운영 정책으로 native answers와 puppet.conf를 생성한다.
JSON에 비밀번호·PAT·개인키 내용을 넣지 않는다. 환경별 수정 입력은 별도 보관하고 pull 전에 백업한다.
config/server/package-lists는 설치할 패키지 이름이며, packages는 다운로드한 실제 파일이다. 상대 파일 경로는 bootstrap 기준이다.

## server.json 속성 설명

실제 입력은 [Active](config/server/server_active.json) 또는 [Standby](config/server/server_standby.json)를 선택한다. 기본은 Active다. 이미 합의한 DNS·포트·최초 CA 모드는 채워져 있다. 패키지 버전은 공통 config/version.json에서 관리한다. 패키지 서명 키의 승인 지문은 별도 config/keys 기록에서 읽는다.

표의 `<…>`는 설명용 자리표시자이며 그대로 입력하면 안 된다. 예시 버전도 실제 반입 패키지와 대조한다. 아직 확인하지 않은 노드 CA 지문은 JSON의 null을 유지하고, 미확정 패키지 release는 공통 버전 정책과 승인된 반입 파일로 확인한다. 패키지 서명 지문·번들 해시는 아래 별도 승인 기록에서 관리한다.

| 속성 | 의미·현재 기준 | 예시 |
| --- | --- | --- |
| os.id / os.version / os.architecture | 관리 서버 OS·주 버전·CPU. 현재 rocky / 9 / x86_64 | `"rocky"` / `"9"` / `"x86_64"` |
| host_fqdn | 로컬 짧은 hostname으로 생성할 서버 고유 DNS. 정적 FQDN도 지원 | `"{host_name}.host.internal"` |
| puppet_certname | 두 관리 서버가 공유할 leaf 인증서 신원. host_fqdn과 달라도 됨 | `"foreman.zootopia.test.internal"` |
| foreman_fqdn | 웹/API 접속 이름. 현재 foreman.zootopia.test.internal, NLB443 | `"foreman.zootopia.test.internal"` |
| foreman_service_fqdn | ENC·Facts·Report·Proxy 내부 연동 이름. 같은 공통 DNS의 NLB7443 사용 | `"foreman.zootopia.test.internal"` |
| puppet_fqdn | Agent의 일반 Catalog 통신 이름. 같은 공통 DNS의 NLB8140 사용 | `"foreman.zootopia.test.internal"` |
| ca_fqdn / ca_port | 인증서 발급·갱신 경로. 같은 공통 DNS / 28140. NLB 뒤 CA는8140 | `"foreman.zootopia.test.internal"` / `28140` |
| ca_mode | 내장 CA 방식의 기존 선택값. 현재 internal_primary만 지원하며 활성 여부는 ca_enabled로 결정 | `"internal_primary"` |
| ca_enabled | CA 역할을 지정하는 Boolean. Active true / Standby false | `true` 또는 `false` |
| server_certificate_sans | 공유 leaf에 포함할 실제 두 서버의 추가 DNS SAN 목록. 와일드카드는 지원하지 않음. 공통 서비스 이름과 로컬 host_fqdn은 자동 포함 | `["server1.host.internal", "server2.host.internal"]` |
| repositories.mode | existing 유지. 외부 제품 repo 등록 대신 반입 저장소를 사용 | `"existing"` |
| repositories.enabled_ids | 설치 시 허용할 저장소 ID 목록. foreman-import와 필요한 승인 OS/DB repo ID를 실제 서버에서 확인 | `["foreman-import", "<승인 OS 저장소 ID>", "<승인 DB 저장소 ID>"]` |
| repositories.local_id | 생성할 file:// 저장소 ID. 현재 foreman-import | `"foreman-import"` |
| service_tls_paths.foreman_directory | Foreman 내부 TLS용 인증서·키 사본의 기준 디렉터리. 기본 /etc/pki/tls | `"/etc/pki/tls"` |
| service_tls_paths.proxy_directory | Proxy 내부 TLS용 인증서·키 사본의 기준 디렉터리. 기본 /etc/foreman-proxy | `"/etc/foreman-proxy"` |
| directory_reference | 서비스별 설치·설정·로그·CA·SSL·Java 경로를 기록한 참고 목록. 스크립트는 읽지 않으며 값을 바꿔도 설치 경로가 변경되지 않음 | `directory_reference.foreman.configuration: "/etc/foreman"` — 참고용 |

키·경로 목록의 세부 의미는 [리눅스 경로](../docs/operations/LINUX_PATHS.md), 통신과 인증서 용도는 [구간별 TLS](../docs/architecture/ACM_AND_BACKEND_TLS.md)를 따른다.
Java 버전 기준은 공통 version.json의 java 항목이며 [설치 시작 안내](README.md)의 별도 RPM 설치·실행 경로 검증 단계를 따른다.

### 서버별 FQDN을 공통 JSON에서 생성

```json
"host_fqdn": "{host_name}.host.internal",
"puppet_certname": "foreman.zootopia.test.internal"
```

관리 서버의 CA·설정 계획을 만들 때 host_fqdn의 {host_name}에 로컬 hostname -s를 넣는다. server1/server2에서 서로 다른 호스트 FQDN을 생성하되 공유 puppet_certname은 공통 DNS로 유지한다.
JSON 원본은 변경하지 않는다. 기존 private 입력에 puppet_certname 패턴이 있으면 호환을 위해 치환하지만, 새 두 파일의 puppet_certname은 공유 신원이다. 공통 NLB FQDN과 Agent certname을 자동 변경하지 않는다.
하나의 소문자 DNS label만 허용하고 FQDN·공백·개행·셸 표현식은 거부한다. 임의 JSON 문자열을 셸 코드로 실행하거나 환경변수 전체를 치환하지 않는다. 기존 정적 FQDN도 계속 지원한다.
설정 적용 전 hostname -f가 생성된 FQDN과 일치해야 하며 실제 DNS/hosts와 인증서 SAN도 준비해야 한다. 스크립트가 OS hostname이나 DNS를 변경하지 않는다.
계획을 노트북/Runner에서 실행하면 그 실행 호스트의 이름을 사용하므로 실제 대상 서버에서 계획을 확인한다. 기존 인증서가 있는 서버의 hostname 변경은 자동 신원 이전이 아니다.

**Standby는 후속 HA 준비용이다.** ca_enabled=false인 설정 계획은 server_ca=false를 생성하고 ca-init를 거부한다. 전체 configure --apply는 아직 RDS·EFS·CA 서비스 전환 구현/검증 전이라 차단한다. 패키지 준비와 설정 계획을 실제 HA 설치 완료로 보지 않는다.

### 반입 RPM에서 버전 확인

프로젝트 루트에서 조회만 한다. 설치 명령이 아니다.

```sh
rpm -qp --qf '%{NAME} %{VERSION}-%{RELEASE} %{ARCH}\n' bootstrap/packages/rpm/*.rpm
```

출력의 패키지 이름과 VERSION-RELEASE를 config/version.json의 server 또는 agent 항목에 고정할 수 있다. PostgreSQL 기본값은 사용자가 확인한 `16.16-1.module+el9.9.0+40523+330be0f8`으로 고정했다. 다른 빌드로 변경할 때도 승인한 전체 VERSION-RELEASE를 공통 server.postgresql-server에 지정한다.
동일 패키지의 여러 버전이 있으면 승인한 하나를 선택하며 의존성·서명을 검증한다.

## 공통 버전 관리

[config/version.json](config/version.json)만 수정한다. 기존 versions.json은 제거했으며 서버·Agent 배포 입력의 package_versions도 제거했다.

| 항목 | 내용 |
| --- | --- |
| server | Rocky9 x86_64 관리 서버 패키지별 버전. Foreman5.0.1-1.el9, installer/Proxy5.0.1-1.el9, OpenVox Server9.2.0-1.el9, Agent9.4.0-1.el9, plugin11.2.1-1.fm5_0.el9 |
| server.postgresql-server | `16.16-1.module+el9.9.0+40523+330be0f8`. 공식 Rocky 파일 링크로 확인한 전체 VERSION-RELEASE. 변경 시 이 항목 수정 |
| agent | Ubuntu20/22/24/26·Rocky8/9·Amazon2/2023 × x86_64/aarch64의 16개 버전 기준 |
| database | 로컬 PostgreSQL major16 → 서울(ap-northeast-2) Aurora PostgreSQL Serverless v2 16 계열. engine aurora-postgresql / class db.serverless / engine mode provisioned. rds_minor는 생성 가능 옵션 조회 후 확정 |
| java | java-21-openjdk-headless, major21·최소21.0.13. 실제 RPM 설치·JAVA_BIN 지정은 수동 |

### 버전 문자열 해석

| 예시 | 동작 |
| --- | --- |
| 9.4.0-1.el9 | 정확한 전체 버전. 설치 후에도 일치 확인 |
| 9.4.0 | 승인한 플랫폼 번들의 openvox-agent 한 개에서 전체 버전을 추출. 다른 patch인9.4.1은 허용하지 않음 |
| 16.* | PostgreSQL16 계열 정책. 승인한 PostgreSQL 서버 RPM 한 개의 전체 버전을 추출. 17은 허용하지 않음 |
| null | Ubuntu20처럼 버전/패키지 지원이 미확정. 설치 허용을 뜻하지 않음 |

제품 버전/major 정책은 인터넷 최신 버전 조회가 아니다. 동일 번들에 후보가 여러 개이거나 일치하지 않는 버전이면 중단한다. 추출된 전체 버전은 plan에 표시하고 설치 후 동일한지 확인한다.
기존 private 입력의 package_versions는 공통 정책에 일치하는 경우만 호환용으로 읽는다. 새 입력에서는 이 속성을 추가하지 않는다.
승인 키·서명·번들 해시·OS/CPU 검증은 그대로 유지한다. 제품 버전 숫자가 일치한다고 보안 취약점 해소나 실제 통합 검증 완료를 뜻하지 않는다.

### PostgreSQL minor 보안 수정 기준

2027-01-02 공식 PostgreSQL 태그와 릴리스 노트에서 **16.16 / 2026-11-12**를 확인해 로컬 minor 목표를16.16으로 정했다. 알려진 보안 수정이 포함된 정식 릴리스라는 근거이며 취약점이 전혀 없다는 보장은 아니다.
server.postgresql-server는 `16.16-1.module+el9.9.0+40523+330be0f8`으로 고정했다. database.local_rpm에 사용자가 제공한 공식 파일 링크를 기록했다. el9.9.0 모듈 빌드이므로 실제 대상 Rocky 세부 버전·의존성·원본 module metadata를 확인한다.
database.local_minor와 rds_target_minor는16.16이다. rds_target_minor는 희망 목표이며 실제 서울 Aurora 제공 확인값 rds_minor는 아직 null이다. local_rpm_verified=false는 RPM 서명·의존성·설치 검증 미완료를, rds_version_verified=false는 Aurora 생성 가능 여부 미확인을 뜻한다. 공식 RPM 링크의 사용자 확인과 설치 검증은 구분한다. 이 표시는 자동 승인을 대신하지 않는다.
Rocky 패키지와 Aurora 보안 수정/가용 버전을 확인한 뒤 반입·이전을 진행한다. Aurora가 아직16.16을 제공하지 않으면 기존 버전을 안전하다고 추정하거나 목표값을 제공 확인값으로 복사하지 않는다.
근거는 version.json의 database.security_review와 [공식 릴리스 노트](https://github.com/postgres/postgres/blob/REL_16_16/doc/src/sgml/release-16.sgml)에 기록했다.

### Agent 플랫폼별 기준

| OS | x86_64 | aarch64 |
| --- | --- | --- |
| Ubuntu20.04 | 미확정·설치 차단 | 미확정·설치 차단 |
| Ubuntu22.04/24.04/26.04 | 9.4.0 | 9.4.0 |
| Rocky8 | 9.4.0 | 9.4.0 |
| Rocky9 | 9.4.0-1.el9 확인값 | 9.4.0 |
| Amazon Linux2 | 8.33.0 | 8.33.0 |
| Amazon Linux2023 | 9.4.0 | 9.4.0 |

각 배포판·CPU의 정확한 release·서명·제공 여부는 실제 반입 패키지로 검증한다. EL9 release를 EL8·Ubuntu·Amazon 또는 미확인 ARM 패키지에 복사하지 않는다.
공통 버전 해석 회귀 검증은 bash tests/version_policy_test.sh로 실행한다. 임시 텍스트 metadata fixture와 읽기 전용 plan만 사용하며 실제 설치·서명 검증 테스트는 아니다.

## 고정 파일 위치와 검증값

관리 서버 입력과 플랫폼별 Agent JSON에는 파일 위치를 반복 입력하지 않는다.

| 자료 | bootstrap 기준 고정 위치 |
| --- | --- |
| 관리 서버 RPM·repodata | packages/rpm/ |
| 플랫폼별 Agent 번들·SHA256SUMS | packages/agent/<OS>-<버전>-<아키텍처>/ |
| Foreman/OpenVox 공개키 | config/keys/foreman.pub, openvox.pub |
| 승인한 공개키 주 지문 | config/keys/foreman.fingerprint, openvox.fingerprint |
| 승인한 Agent SHA256SUMS 자체의 해시 | config/agent/<OS>-<버전>-<아키텍처>.manifest.sha256 |

예를 들어 Rocky9 x86_64 번들은 packages/agent/rocky-9-x86_64/에서 읽고, 승인 해시는 config/agent/rocky-9-x86_64.manifest.sha256에서 읽는다.
지문 기록은 40자리 대문자 hex, 해시 기록은 64자리 hex 한 줄이며 shell 코드가 아닌 데이터로 읽는다. 심볼릭 링크 기록은 허용하지 않는다.
config/keys/foreman.fingerprint는 아직 미확정으로 비어 있다. OpenVox 지문은 기존 선택값이며 실제 반입 키·독립된 공식 지문과 대조해야 한다. 공개키 원본과 Agent 해시 기록은 사용자가 준비한다.

신뢰한 다운로드 환경에서 공식 출처·서명/저장소 metadata를 검증하고 번들을 승인한 뒤 해시를 기록한다. **출처를 확인하지 않은 번들과 함께 받은 SHA256SUMS를 해싱하는 것만으로 승인하지 않는다.**

```sh
# 프로젝트 루트, 승인한 Rocky9 x86_64 번들의 경우
sha256sum bootstrap/packages/agent/rocky-9-x86_64/SHA256SUMS \
  | cut -d ' ' -f1 > bootstrap/config/agent/rocky-9-x86_64.manifest.sha256
```

이 기록은 JSON에서 제거한 packages.manifest_sha256 역할을 대신한다. 누락·형식 오류·해시 불일치 시 설치는 차단된다. 키 지문·RPM 서명·Agent 패키지 버전·CPU·전체 번들 해시 검증은 유지한다.
기존 JSON의 repository_keys·repository_key_files·packages·repositories.local_path는 호환용으로 계속 읽는다. 명시한 이전 값이 있으면 그것을 사용하며 새 고정 위치로 자동 이동/변환하지 않는다. 새 입력에는 이 속성을 추가할 필요 없다.

고정 경로·승인 기록·이전 JSON 호환의 계획 검증은 프로젝트 루트에서 다음으로 실행한다. 임시 텍스트 fixture만 사용하며 패키지 설치나 실제 RPM 서명 검증을 수행하는 테스트는 아니다.

```sh
bash tests/artifact_paths_test.sh
```

## 개발/운영 Server1의 단계

관리 서버는 repo.sh → Java RPM 수동 설치·경로 지정 → openvox-install.sh → foreman-install.sh → ca-init.sh → configure.sh 순서다.
실행 전 각각 계획을 검토하고 --apply한다. repo.sh는 키 지문·RPM 서명·아키텍처를 확인한 뒤 file:// repo를 만든다.
install은 지정 ID만 허용하고 제품 주소를 반입 경로로 고정한다. 별도로 허용한 OS/DB repo와 installer가 볼 활성 repo도 승인된 내부 저장소여야 한다.
CA는 기존 상태를 재생성하지 않으며 최초 구성 후 전체 상태를 일관성 있게 백업한다. config는 기존 비밀값을 보존하고 native answers를 병합한다.
현재 자동 적용 범위는 최초 Server1·로컬 DB다. RDS·Server2·CA 승계는 후속이며 [단계별 구축](../docs/installation/PHASED_ROLLOUT.md)을 따른다.
웹은 NLB TLS443→HTTP80, 내부는 TCP7443→HTTPS443, Agent는 TCP8140 passthrough다. 내부 HTTPS는 내장 CA가 발급한 노드 인증서로 구성한다.
[구성 계획](../docs/architecture/dev-plan.yaml)은 실행 입력이 아니다. AWS/NLB를 이 설치기가 생성하지 않는다.

## Agent 설치·인증서 등록

배포용 입력은 **config/agent/{OS}-{버전}-{아키텍처}.json**에서 선택한다. 아래 플랫폼별 목록을 참고한다. 루트의 중복 agent.json은 제거했다. Agent 설치·설정에는 --config로 플랫폼 파일을 반드시 지정하며 기본 플랫폼을 자동 선택하지 않는다. 어느 파일이든 대상 노드 한 대의 설치 입력이며 전체 노드 공통의 고정 certname을 뜻하지 않는다.

외부 repo 등록 단계는 없다. OS·CPU가 같은 대상 노드에서 반입한 Agent·의존성 번들을 사용한다.
예: bootstrap/packages/agent/ubuntu-24.04-x86_64/ 안에 DEB와 SHA256SUMS를 넣는다. Rocky/AL은 별도 폴더에 RPM을 넣는다.
관리 서버의 openvox-agent는 현재 설치기에서 Ruby/Puppet 런타임으로도 사용하므로 필요하다. 서버에서 Agent 데몬을 주기적으로 실행하는 것과 패키지 필요 여부는 별개다.
Agent만 설치할 때 Java는 필요 없다. 대상 노드에 공통 관리 서버 RPM 묶음을 복사해 설치하지 않는다.

다운로드 환경에서 먼저 공식 RPM 서명 또는 Debian의 서명된 저장소 metadata와 패키지 해시를 검증한다.
그 뒤 **해당 번들 폴더에서** 파일명만 담은 목록을 만든다. 두 명령 중 해당 확장자만 사용한다.

```sh
sha256sum -- *.deb > SHA256SUMS
# RPM 번들이라면 위 대신 다음을 실행
# sha256sum -- *.rpm > SHA256SUMS
sha256sum SHA256SUMS
```

마지막 64자리 값을 별도 신뢰 경로로 승인한 뒤 config/agent/<플랫폼>.manifest.sha256에 해시 한 줄로 기록한다. 해당 파일은 받은 번들 자체와 별도로 승인·관리한다.
번들과 함께 받은 검증되지 않은 목록을 그대로 신뢰하지 않는다. 이는 자체 생성한 해시만으로 공식 출처를 증명한다는 뜻이 아니다.

표의 `<…>`는 설명용 자리표시자이며 그대로 입력하면 안 된다. 예시 버전도 실제 반입 패키지와 대조한다. 아직 확인하지 않은 노드 CA 지문은 JSON의 null을 유지하고, 미확정 패키지 release는 공통 버전 정책과 승인된 반입 파일로 확인한다. 패키지 서명 지문·번들 해시는 아래 별도 승인 기록에서 관리한다.

| Agent 입력 | 내용 | 예시 |
| --- | --- | --- |
| os | 실제 OS·버전·CPU. x86_64/aarch64 입력이며 DEB 내부 arch는 amd64/arm64 | `{"id":"ubuntu","version":"24.04","architecture":"x86_64"}` |
| puppet_fqdn | Agent가 Catalog를 요청할 서버 이름. 현재 foreman.zootopia.test.internal, 기본8140 | `"foreman.zootopia.test.internal"` |
| ca_fqdn / ca_port | CA 접속 이름·외부 포트. 현재 같은 공통 DNS / 28140 | `"foreman.zootopia.test.internal"` / `28140` |
| certname | 대상 Agent마다 다른 고유 신원. Foreman 등록 호스트 이름과 일치시키며 Server1 certname을 복사하지 않음 | `"aws-dev-node-001.test.internal"` — 대상마다 다르게 지정 |
| puppet_environment | Agent가 사용할 Puppet 코드 환경. 개발 development / 운영 production. Foreman 분류와 일치 | `"development"` |
| puppet_ca_fingerprint | Server1 내장 CA 구성 후 별도 신뢰 경로로 확인할 CA 인증서의 SHA256 지문. GPG 키 지문·ACM 지문과 다름 | `"<내장 CA 인증서의 SHA256 지문>"` — 실제 CA 구성 후 확인 |

```sh
bash bootstrap/agent/install.sh --config bootstrap/config/agent/ubuntu-24.04-x86_64.json
bash bootstrap/agent/config.sh --config bootstrap/config/agent/ubuntu-24.04-x86_64.json
```

각각 --config로 같은 플랫폼 파일을 지정한다. 기본은 plan이며 --apply로 해당 단계를 적용한다.
계획부터 manifest·모든 파일 해시를 검사한다. apply는 실제 OS/CPU, 패키지 metadata의 arch·Agent 버전도 확인한다.
RPM은 공개키 지문·모든 RPM 서명도 검사하고 dnf/yum --disablerepo=* 및 localpkg_gpgcheck=1로 설치한다.
DEB는 해시로 승인한 반입 파일만 전달하고 외부 APT source를 비우며 --no-download로 설치한다. 개별 DEB GPG 서명을 검사한다고 주장하지 않는다.
OS 의존성 RPM의 승인 키는 사전에 준비하고, 누락 의존성이 있으면 실패를 우회하지 말고 번들을 보충한다.
단일 번들에 Agent 버전은 하나만 둔다. SHA256SUMS는 모든 설치 패키지를 파일명만으로 정확히 한 번씩 나열한다.
Role·deploy_env·team·dr_site·puppet_managed는 Foreman 등록/중앙 분류 값이므로 플랫폼별 Agent JSON에 추가하지 않는다.
config는 puppet.conf를 작성하고 인증서 bootstrap 명령을 안내한다. 자동 CSR 승인·정기 실행 활성화는 하지 않는다.
내장 CA 지문 검증·CSR 승인·첫 적용·Foreman Report·두 번째 무변경 성공을 확인한 뒤 정기 실행을 활성화한다.
패키지 설치 스크립트 자체의 동작/서비스 시작 여부도 테스트 노드에서 확인한다.

## 플랫폼별 Agent JSON 선택

OS·버전·아키텍처별로 16개 파일을 준비했다. Ubuntu 20.04 두 파일은 미지원 대상을 다른 OS로 속여 설치하지 않도록 명시한 준비용이며, 기존 설치기는 계속 거부한다. 나머지 14개도 실제 패키지 제공·설치 성공을 보장하는 목록은 아니다.

| 설정 파일 | Agent 버전 기준 | 상태 |
| --- | --- | --- |
| [ubuntu-20.04-x86_64.json](config/agent/ubuntu-20.04-x86_64.json) | 지원·버전 확인 TODO | 설치기 거부·사전 준비용 |
| [ubuntu-20.04-aarch64.json](config/agent/ubuntu-20.04-aarch64.json) | 지원·버전 확인 TODO | 설치기 거부·사전 준비용 |
| [ubuntu-22.04-x86_64.json](config/agent/ubuntu-22.04-x86_64.json) | 9.4.0 계열, release 미확인 | 입력 지원·실기 검증 필요 |
| [ubuntu-22.04-aarch64.json](config/agent/ubuntu-22.04-aarch64.json) | 9.4.0 계열, release 미확인 | 입력 지원·실기 검증 필요 |
| [ubuntu-24.04-x86_64.json](config/agent/ubuntu-24.04-x86_64.json) | 9.4.0 계열, release 미확인 | 입력 지원·실기 검증 필요 |
| [ubuntu-24.04-aarch64.json](config/agent/ubuntu-24.04-aarch64.json) | 9.4.0 계열, release 미확인 | 입력 지원·실기 검증 필요 |
| [ubuntu-26.04-x86_64.json](config/agent/ubuntu-26.04-x86_64.json) | 9.4.0 계열, release 미확인 | 입력 지원·실기 검증 필요 |
| [ubuntu-26.04-aarch64.json](config/agent/ubuntu-26.04-aarch64.json) | 9.4.0 계열, release 미확인 | 입력 지원·실기 검증 필요 |
| [rocky-8-x86_64.json](config/agent/rocky-8-x86_64.json) | 9.4.0 계열, release 미확인 | 입력 지원·실기 검증 필요 |
| [rocky-8-aarch64.json](config/agent/rocky-8-aarch64.json) | 9.4.0 계열, release 미확인 | 입력 지원·실기 검증 필요 |
| [rocky-9-x86_64.json](config/agent/rocky-9-x86_64.json) | 9.4.0-1.el9 반영 | 입력 지원·실기 검증 필요 |
| [rocky-9-aarch64.json](config/agent/rocky-9-aarch64.json) | 9.4.0 계열, release 미확인 | 입력 지원·실기 검증 필요 |
| [amzn-2-x86_64.json](config/agent/amzn-2-x86_64.json) | 8.33.0 계열, release 미확인 | 입력 지원·실기 검증 필요 |
| [amzn-2-aarch64.json](config/agent/amzn-2-aarch64.json) | 8.33.0 계열, release 미확인 | 입력 지원·실기 검증 필요 |
| [amzn-2023-x86_64.json](config/agent/amzn-2023-x86_64.json) | 9.4.0 계열, release 미확인 | 입력 지원·실기 검증 필요 |
| [amzn-2023-aarch64.json](config/agent/amzn-2023-aarch64.json) | 9.4.0 계열, release 미확인 | 입력 지원·실기 검증 필요 |

아키텍처 입력은 x86_64/aarch64로 통일한다. Ubuntu의 실제 DEB 아키텍처는 각각 amd64/arm64다.
EL9 패키지 release를 Ubuntu·EL8·Amazon 또는 확인되지 않은 ARM 패키지에 복사하지 않는다. AL2는 기존 8.33.0 계열 예외를 유지한다.

프로젝트 루트에서 대상에 맞는 파일을 **설치와 설정 양쪽에 동일하게** 전달한다. 기본 실행은 계획 확인이다.

```sh
bash bootstrap/agent/install.sh --config bootstrap/config/agent/rocky-9-x86_64.json
bash bootstrap/agent/config.sh --config bootstrap/config/agent/rocky-9-x86_64.json
```

각 계획을 검토하고 해당 단계의 조건을 충족한 뒤 각각 --apply를 붙인다. 설정 계획은 OpenVox의 Ruby 런타임이 설치된 뒤 실행할 수 있다.
--config 파일 경로는 실행 위치 기준이다. 공개키·패키지·승인 기록은 아래 고정 위치에서 찾는다. 선택한 JSON의 OS·버전·아키텍처로 Agent 번들 경로를 결정하므로 JSON 위치나 현재 작업 폴더에 따라 바뀌지 않는다.

플랫폼 JSON은 환경/노드별 설정의 기본 입력으로 사용한다. 배포 시 해당 파일의 사본에 고유 certname, 실제 코드 환경, 내장 CA 지문을 채운다. Agent 버전은 공통 version.json의 해당 플랫폼 항목에서 관리한다. 번들 manifest 해시는 플랫폼별 승인 기록 파일에 별도로 작성한다. 여러 노드에 같은 certname을 재사용하지 않는다.
현재는 파일 선택과 입력 작성이 수동이며 user-data가 OS를 자동 감지하거나 여러 설정을 병합하는 기능은 추가하지 않았다. null은 미확정 값으로 유지하며 잘못된 값으로 설치 차단을 우회하지 않는다.

## 중앙 파라미터와 이전 구성

Role·팀·환경은 Foreman 중앙에서 관리한다. agent 입력의 deploy_env/team/dr_site/tls로 덮어쓰지 않는다.
이전 Facts·Agent 신원·외부 PKI 자료는 자동 삭제하지 않으며 [등록 설계](../docs/architecture/LOOKUP_AND_REGISTRATION.md)를 따른다.

## user-data 최초 Foreman 등록

[등록 함수 안내](../docs/installation/USER_DATA_REGISTRATION.md)를 따른다. user-data/register.sh 및 go 구현이 API payload를 만든다.
user-data/register-call.sh는 호출 방식이다. 설치와 API 등록·Agent 인증서 등록은 각각 별도 단계다.

## 검증과 한계

설치 계획 테스트는 실제 제품·의존성·서비스·네트워크 통합 테스트가 아니다. 테스트 Agent 한 대에서 먼저 확인한다.
실제 AWS 적용·RDS 이전·HA·업데이트 자동화는 완료되지 않았다.

## Rocky 9 x86_64와 반입 RPM 저장소

관리 서버 RPM·GPG 키는 설치 시작 안내를 따르고, 정확한 버전/정책은 config/version.json으로 관리한다.
PostgreSQL16 AppStream/module 충돌은 사전에 검토한다. installer가 볼 활성 repo도 승인된 내부/반입 저장소로 제한한다.
외부 제품 repo 템플릿과 managed mode는 제거했다. 받은 release RPM을 등록해 외부 다운로드로 전환하지 않는다.

## Java와 런타임 관리

### OpenJDK와 Temurin의 차이

| 이름 | 의미 |
| --- | --- |
| OpenJDK | Java의 오픈소스 구현 프로젝트 |
| Eclipse Temurin | Eclipse Adoptium이 OpenJDK 소스를 빌드·테스트해 제공하는 배포판 |
| Rocky의 java-21-openjdk | Rocky 저장소가 RPM으로 제공하는 OpenJDK 배포본 |

Temurin은 OpenJDK와 무관한 별도 Java 구현이 아니다. 공급자·패키징·업데이트 경로가 다른 OpenJDK 배포판이다.
[OpenJDK 프로젝트](https://openjdk.org/), [Eclipse Temurin 소개](https://adoptium.net/temurin/)를 참고한다.
[jdk.java.net 아카이브](https://jdk.java.net/archive/)에 JDK 21 파일이 있다는 이유만으로 최신 보안 수정이 유지되는 배포본이라고 판단하지 않는다.

### 이번 다운로드·배치 기준

2026-12-11 결정: **Java도 RPM으로 관리한다.** 이전 tar.gz + /opt/java/openvox-current 계획을 대체한다.
관리 서버는 Rocky 9 x86_64, Java 21 LTS이며 사용자 최소 기준21.0.13 이상을 실제 패키지/공급자 보안 공지와 대조한다.
이 버전 하한만으로 모든 취약점이 해소됐다고 판단하지 않는다.

기본 후보 패키지는 java-21-openjdk-headless다. 받은 OpenVox Server RPM의 Requires가 추가 JDK 패키지를 요구하면
그 요구까지 충족한다. 공급자별 RPM 이름을 혼용하거나 --nodeps로 우회하지 않는다.
[Rocky 공식 AppStream RPM](https://dl.rockylinux.org/pub/rocky/9/AppStream/x86_64/os/Packages/j/) 또는 승인된 사내 repo에서
정확한 Java 21 버전과 의존성을 준비하고, 다른 제품과 같은 packages/rpm/에 넣는다. 별도 tar.gz를 중복 운영하지 않는다.

DNF로 버전·서명을 검증해 설치한 후 rpm -ql로 실제 bin/java 경로를 확인한다.
Rocky의 /etc/sysconfig/puppetserver에 JAVA_BIN을 해당 경로로 지정하고 기존 JVM 옵션은 보존한다.
[OpenVox 공식 사전 요구 사항](https://docs.openvoxproject.org/openvox-server/latest/install_pre.html)을 대조한다.
시스템 alternatives/PATH 변경이 서비스에 적용됐다고 가정하지 않고 systemd와 실행 중 프로세스를 확인한다.
현재 bootstrap은 Java RPM 선택·설치·JAVA_BIN 편집을 자동 수행하지 않는다. installer 재실행 뒤 설정 유지도 검증한다.
Agent만 설치한 대상 노드에는 Java가 필요 없고 Agent 내장 Ruby를 사용한다.

### 교체와 다른 런타임의 관리

| 구성 요소 | 관리 방식 |
| --- | --- |
| Java | RPM+DNF로 패키지·의존성 관리. JAVA_BIN으로 OpenVox용 실행 경로 지정 |
| Foreman·플러그인·Smart Proxy | 공식 RPM과 installer로 호환 조합 관리 |
| Foreman용 Ruby·Rails | 호환되는 OS/Foreman RPM 조합. 임의 gem update·런타임 경로 변경 금지 |
| OpenVox Server·Agent와 Agent 내장 Ruby | 제품 패키지 단위 업데이트. 내장 Ruby만 교체하지 않음 |
| PostgreSQL·Apache·OpenSSL | OS/공식 저장소 패키지와 공급자 보안 수정으로 관리 |
| Puppet 코드·Hiera | Git 이력과 배포 버전으로 관리 |
| Node.js·npm·컴파일러 | 직접 소스 빌드할 때 준비. 공식 RPM 설치를 위해 별도 빌드 환경을 운영 서버에 만들지 않음 |

Java 21 패치 업데이트는 새 RPM·의존성 반입 → 개발 검증 → 로컬 repo 갱신 → 정확한 버전 DNF 업데이트 →
JAVA_BIN 경로 재확인 → OpenVox 재시작 → 실제 JVM·Catalog/Report 검증 순서다.
실행 중인 JVM은 RPM을 업데이트해도 재시작 전에는 바뀌지 않는다. 다른 Java 사용 서비스의 영향도 확인한다.

21→25는 사용 중인 OpenVox Server 버전의 Java25 지원을 먼저 확인한다. 필요하면 제품 업데이트도 함께 검증한다.
지원이 확인되면 Java25를 병행 설치 → JAVA_BIN을 실제25 경로로 변경 → 서비스 재시작·검증한다.
문제가 있으면 유지한21로 경로를 되돌려 재시작한다. 패치 downgrade는 이전 RPM·의존성·호환성 검증이 필요하며 DNF history만으로 보장되지 않는다.
Foreman/플러그인 DB 마이그레이션은 Java/RPM 롤백과 별개이므로 DB·설정·CA 백업과 복원 절차를 따른다.

CA 외부 포트는 ca_port=28140이며 NLB에서 backend8140으로 전달한다. server.json과 플랫폼별 Agent JSON 모두 같은 값을 사용한다. 서버의 28140 서비스를 새로 띄우지 않는다. Smart Proxy puppet_url도 공통DNS:28140으로 설정한다.

## 작업 폴더와 인증서 경로

저장소 작업 폴더는 /opt/foreman-puppet 또는 /data/foreman-puppet 등 공백 없는 경로로 옮길 수 있다. 상대 패키지 경로는 이동한 bootstrap 기준이다.
RPM이 설치하는 /usr·/etc·/opt/puppetlabs 등의 프로그램 경로는 패키지에 정해져 있으며 작업 폴더를 옮겨도 바뀌지 않는다.
OpenVox CA 원본은 /etc/puppetlabs/puppetserver/ca, 노드 SSL은 /etc/puppetlabs/puppet/ssl에 유지한다. 현재 실행기는 이 원본 경로 이동을 지원하지 않는다.

내부 Foreman·Proxy에는 ca-init의 **서버 인증서·개인키**를 재사용한다. CA의 ca_key.pem은 복사하지 않는다.
server.json의 service_tls_paths.foreman_directory는 기본 /etc/pki/tls이며 certs/의 CA·서버 인증서와 private/의 서비스 키에 배치한다.
service_tls_paths.proxy_directory는 기본 /etc/foreman-proxy이며 openvox-ca.pem·openvox-cert.pem·openvox-key.pem에 배치한다.
Foreman 키는 root:root 0600, Proxy 키는 root:foreman-proxy 0640이다. Puppet의 연동 클라이언트는 원본 노드 키를 사용하며 원본 권한을 넓히지 않는다.
사용자 경로라면 certs·private 및 Proxy 디렉터리를 사전에 준비해야 한다. 소유자는 root, 타 사용자 쓰기는 금지하고 Proxy 경로의 모든 상위 디렉터리에 그룹/기타 탐색 권한이 필요하다.
SELinux를 사용하는 Rocky에서는 사용자 경로의 적절한 fcontext 정책을 사전에 등록·검증한다. restorecon만으로 임의 경로의 서비스 접근이 허용되지는 않는다.
실행기는 심볼릭 링크 경로를 거부하고 policycoreutils의 /usr/sbin/restorecon으로 파일 context를 복원한다. 실제 httpd·Proxy·Puppet의 파일 접근/인증은 설치 후 검증한다.
기존 서버 인증서에 새 SAN이 없으면 CA를 재생성하지 말고 기존 CA로 노드 인증서를 재발급하는 절차가 필요하다.
RPM 서명 공개키는 서비스 TLS와 다른 용도이며 반입 RPM도 서명·승인 키 지문 검증을 유지한다.

서비스별 실제 리눅스 설정·로그·데이터 경로와 조회 명령은 [리눅스 경로 안내](../docs/operations/LINUX_PATHS.md)를 따른다.

## CA 설치 범위와 후속 구성

현재 bootstrap은 관리 Server1에 공동 배치하는 최초 내장 CA 구성을 대상으로 한다. EFS 마운트·CA2 비활성 Standby·전환 스크립트·전용 CA 서버 설치를 자동 수행하지 않는다.
Server1용 ca-init/configure를 CA2 승격에 그대로 재실행하지 않는다. 기존 CA 승계 시 새 CA를 생성하지 않는다. 관리 서버는 공유 leaf 신원·개인키를 사용하며 각 host_fqdn과 Agent 노드 신원은 구분한다.
전용 CA는 추후 분리한다. EFS 검증·fencing·SSH 활성화/직접 검증·CA TG 변경과 SSM 없는 자동화 계획은 [장애 대응](../docs/operations/FAILURE_RUNBOOK.md)을 따른다.

## Active·Standby 설정 선택

```sh
# 최초 Active: 기본 입력과 동일, 계획 확인
bash bootstrap/server/configure.sh --config bootstrap/config/server/server_active.json
# 후속 Standby: CA 비활성 설정 계획만 확인
bash bootstrap/server/configure.sh --config bootstrap/config/server/server_standby.json
```

두 파일의 차이는 ca_enabled 하나다. ca_mode는 내장 CA 방식을 고르고 ca_enabled는 활성 여부를 고른다. server_ca만 false로 만들었다고 RDS·EFS·단일 CA 전환이 완료되지 않는다. Standby 전체 apply는 현재 명시적으로 차단한다.

OpenVox 9.2.0 내장 CA의 SAN 와일드카드 제한은 [공식 검증 코드](https://github.com/OpenVoxProject/openvox-server/blob/9.2.0/src/clj/puppetlabs/puppetserver/certificate_authority.clj#L1162)를 따른다. 상위 도메인을 SAN에 넣는 것만으로 하위 호스트가 포함되지 않는다.
