# 설치 시작 안내

**관리 서버 최초 구축은 이 문서 한 곳의 순서로 진행한다.** 관리 서버는 Rocky Linux 9 x86_64,
NLB + Server1 + 로컬 PostgreSQL 구성이다. 설치 후 작업은 [운영·관리 안내](../docs/operations/README.md)에서 시작한다.
실제 서버 설치·통합은 아직 미검증이며 plan 테스트 통과와 구분한다.

## 1. 패키지 준비

서버에서 받을 수 있는 승인 저장소는 직접 사용하고, 나머지는 외부에서 의존성까지 받아 반입한다.
PostgreSQL만 내부 조회 가능하다고 확인했으며 **16.x 제공 여부는 확인 필요**하다.
외부 다운로드 작업만 다른 AI에게 맡길 때는 [맥북 요청서](../docs/installation/MACOS_RPM_BUNDLE_AI_REQUEST.md)를 전달한다.

### 설치할 패키지

**설치 준비 버전 기준 (2026-12-11 갱신)**. 관리 서버는 Rocky Linux 9 x86_64이며 아래 조합으로 준비한다.
선택 버전과 전체 패키지 릴리스/Java 빌드는 구분한다. 현재 표는 최신 버전이나 실기 통합 검증 완료를 뜻하지 않는다.

| 구성 요소·패키지명 | 역할 | 준비할 버전 | 준비 방법 |
| --- | --- | --- | --- |
| `foreman` | 웹·API·노드 관리 | **5.0.1-1.el9** — 사용자가 반입 버전 확인 | 외부 다운로드·반입 |
| `foreman-installer` | 설치·설정 도구 | **5.0.1-1.el9** | 외부 다운로드·반입 |
| `foreman-proxy` | Smart Proxy | **5.0.1-1.el9** | 외부 다운로드·반입 |
| `rubygem-foreman_puppet` | Foreman Puppet 플러그인 | **11.2.1-1.fm5_0.el9** — 사용자가 반입 버전 확인 | 외부 다운로드·반입 |
| `openvox-server` | Catalog 생성·Agent 통신·내장 CA | **9.2.0-1.el9** — 사용자가 반입 버전 확인 | 외부 다운로드·반입 |
| `openvox-agent` | 관리 서버 런타임·Agent | **9.4.0-1.el9** — 관리 서버 반입 버전 확인 | 외부 다운로드·반입 |
| `postgresql-server` | 로컬 DB → 추후 Aurora PostgreSQL Serverless v2 | `16.16-1.module+el9.9.0+40523+330be0f8` — 사용자가 공식 Rocky RPM 링크 확인. 서명·의존성·실제 설치는 별도 검증 | Rocky9 AppStream의 승인한 16.x·의존성·module metadata 준비 |
| `java-21-openjdk-headless` | OpenVox Server용 Java 런타임 | **21 LTS, 최소 21.0.13 이상** — 실제 RPM release 미확정 | Rocky 9 x86_64 RPM·의존성 반입 또는 승인 내부 repo |

이름의 `_`와 `-`를 그대로 사용한다. `foreman_puppet`은 플러그인 이름이며 위 표는 RPM 이름이다.
Ubuntu의 `ruby-foreman-puppet`·`postgresql-16`, PGDG의 `postgresql16-server`와 혼용하지 않는다.
installer·Proxy의 5.0.1-1.el9.noarch RPM은 [공식 목록](https://yum.theforeman.org/latest/el9/x86_64/)에서 확인한 값이다.
플러그인은 [Foreman 5.0 공식 패키징 정의](https://github.com/theforeman/foreman-packaging/blob/rpm/5.0/packages/plugins/rubygem-foreman_puppet/rubygem-foreman_puppet.spec)의 **11.2.1 / Foreman >= 5.0**을 반영했다. 이전 10.1.3 후보를 대체한다. 배포 RPM의 전체 release·서명·실기 통합은 별도 확인한다.
버전 기준은 **bootstrap/config/version.json 한 곳**에서 관리한다. Active/Standby·플랫폼별 Agent JSON에는 package_versions를 작성하지 않는다.
server에는 확인된 전체 RPM 버전을, agent에는 16개 OS/CPU 조합별 제품 버전 또는 전체 버전을 기록했다. PostgreSQL은 server.postgresql-server의 정확한 VERSION-RELEASE와 database의 로컬/RDS major16을 사용한다.
전체 VERSION-RELEASE는 그대로 고정한다. 9.4.0 같은 제품 버전이나 16.* 정책은 승인된 반입 번들에서 해당 패키지 하나의 실제 전체 버전을 읽어 설치 명령에 고정한다. 없거나 여러 후보면 중단하며 인터넷 최신 버전을 자동 선택하지 않는다.
Java의 21 LTS·최소21.0.13 기준도 version.json에 기록했다. Java 선택·설치·JAVA_BIN 확인은 여전히 아래 별도 수동 단계다. 정책 파일만 바꾼다고 실행 중 JVM이 교체되지 않는다.

관리 서버에도 **openvox-agent 패키지가 필요하다**. 현재 설치기는 패키지에 포함된 `/opt/puppetlabs/puppet/bin/ruby`로 CA·설정을 처리하며 OpenVox 설정의 client_package도 openvox-agent다. 서버의 Agent 데몬을 정기 실행할지는 별도 운영 결정이다. 따라서 server.json과 서버 패키지 목록에서 openvox-agent를 제거하지 않는다.

대상 노드에는 Agent와 의존성만 필요하다. 대상 OS/CPU별 번들은 [14개 조합 표](../docs/installation/OS_COMPATIBILITY.md#대상-agent-다운로드-목록)를 따르고 관리 서버 번들과 분리한다.

## 2. 서버에 올릴 파일

패키지는 **foreman-puppet/bootstrap/packages/**, 공개키는 **bootstrap/config/keys/**에 넣는다. 별도의 foreman-setup 폴더는 만들지 않는다.
Git으로 관리하는 설정 원본(config)과 설치 입력(config/server/server_active.json)·공개키(config/keys)·반입 패키지(packages)를 구분한다.

```text
foreman-puppet/                         # 전체를 서버의 /opt/foreman-puppet 에 복사
└── bootstrap/
    ├── server/                        # 실행 파일. 수정해서 값을 넣는 곳이 아님
    │   ├── repo.sh                    # 반입 RPM 검증 + file:// 로컬 저장소 연결
    │   ├── openvox-install.sh         # OpenVox 패키지 설치
    │   ├── foreman-install.sh         # Foreman 패키지 설치
    │   ├── ca-init.sh                 # 최초 CA 구성
    │   └── configure.sh               # 서비스 설정
    ├── config/                        # 설정 원본과 실제 입력
    │   ├── keys/                      # 공개키와 승인 주 지문
    │   ├── server/                    # 관리 서버 설정
    │   │   ├── server_active.json     # 최초 CA 활성 설치 입력 (기본)
    │   │   ├── server_standby.json    # CA 비활성·후속 HA 준비용
    │   │   └── package-lists/         # 관리 서버 설치 패키지 이름
    │   ├── agent/                     # OS·버전·CPU별 Agent JSON
    │   └── version.json              # 공통 제품 버전 기준
    ├── lib/                           # 실행기 내부 구현
    └── packages/                      # 다운로드한 설치 재료 — README 외 Git 제외
        ├── rpm/                       # 관리 서버 RPM·의존성 + repodata/
        └── manifests/                 # 버전·출처·서명·SHA256 기록
```

프로젝트 루트에서 아래 폴더를 만든 뒤 받은 파일을 넣는다.

```sh
mkdir -p bootstrap/packages/rpm bootstrap/config/keys bootstrap/packages/manifests
```

| 받은 파일 | 넣을 곳 |
| --- | --- |
| Foreman·installer·Proxy·플러그인·OpenVox Server/Agent·Java와 의존성 RPM | bootstrap/packages/rpm/ 바로 아래 |
| 검증한 Foreman·OpenVox GPG 공개키 | bootstrap/config/keys/foreman.pub, openvox.pub (고정 파일명) |
| SHA256SUMS·정확한 패키지 버전·출처 | bootstrap/packages/manifests/ (해시 목록의 상대 경로 유지) |
| 다른 OS/CPU용 Agent RPM·Ubuntu DEB | 이 관리 서버 번들과 별도 보관 |
| openvox9-release 같은 release RPM | 외부 repo 등록용. 현재 로컬 저장소 방식에는 필수 아님 |

파일명은 그대로 둔다. 관리 서버에는 Rocky 9 x86_64/noarch용 RPM만 넣고 Java도 RPM으로 준비한다.
Git에는 빈 입력 양식이 포함되며 받은 RPM·키 등 실제 반입 파일은 포함되지 않는다. 승인된 반입 경로로 별도 복사한다.
기존 local 폴더가 있으면 [이전 경로 이동 안내](packages/README.md#기존-local-폴더를-사용했다면)에 따라 파일을 옮기고 입력 경로를 맞춘다.
기존 입력은 예제로 덮어쓰지 않는다. 입력 JSON에는 비밀번호·PAT·개인키 내용을 넣지 않는다. 운영 환경별 수정본은 별도 보관하고 업데이트 전에 기존 입력을 백업한다.
기존 file:// 경로에서 새 고정 경로로 옮겼다면 로컬 저장소 준비 단계를 다시 실행한다.

서버에서는 프로젝트 전체가 /opt/foreman-puppet에 있게 한다. server/*.sh만 떼어 복사하지 않는다.

```sh
cd /opt/foreman-puppet
ls bootstrap/server/repo.sh
ls bootstrap/packages/rpm/*.rpm
```

실제 입력은 아래 5번에서 bootstrap/config/server/server_active.json을 직접 편집한다.
내부 HTTPS는 ca-init이 OpenVox 내장 CA로 발급한 Server1 인증서를 재사용한다. 별도 서비스 CA/인증서를 수동 반입하지 않는다.
GPG 키는 패키지 검증용이고 이 서비스 인증서와 다르다. 개인키·PAT·비밀번호는 공통 번들이나 Git에 넣지 않는다.
NLB 웹용 ACM과 내부 OpenVox CA는 별개다. CA 서명용 개인키는 서비스에 배포하지 않는다.

## 3. 사전 점검

아래 명령은 **관리 대상 EC2**에서 프로젝트 루트로 이동한 뒤 실행한다. 로컬 맥북에서 --apply를 실행하지 않는다.

```sh
cd /opt/foreman-puppet
bash scripts/collect-offline-platform.sh > /root/platform-report.txt
bash scripts/server-preflight.sh --help
```

preflight에는 실제 host/Foreman/Puppet/CA/내부 서비스 FQDN 5개를 전달한다.
OS·CPU·사양·DNS·기존 80/443/8140/8443/5432 충돌을 확인한다. 기존 서비스가 있으면 덮어쓰지 않는다.
[NLB 설정](../docs/installation/NLB_CONFIGURATION.md)의 DNS·경로·SG도 준비한다. preflight는 AWS/NLB/TLS를 검증하지 않는다.
Bash·jq·GPG·OpenSSL·coreutils·util-linux·RPM·DNF 등 실행기에 필요한 사전 도구와 누락 의존성은 승인 저장소/반입 번들로 준비한다.

## 4. 반입 파일 검증과 로컬 저장소

1. 해시 목록 기준 경로에서 `sha256sum -c SHA256SUMS`로 무결성을 확인한다. 출처·GPG 주 지문도 별도로 대조한다.
2. packages/rpm/repodata가 없으면 createrepo_c가 준비된 다운로드 환경/서버에서 아래를 실행한다. 맥북은 [번들 요청서](../docs/installation/MACOS_RPM_BUNDLE_AI_REQUEST.md)의 컨테이너를 사용한다.

```sh
createrepo_c bootstrap/packages/rpm
```

일반 RPM 번들 기준이다. module 패키지를 반입하면 원본 module metadata를 보존하는 방식이 필요하며 단순 재생성으로 대체하지 않는다.
3. 5번 입력을 작성한 후 6번 repo.sh로 config/keys의 승인 지문·RPM 서명·아키텍처를 검증하고 로컬 저장소 파일을 만든다. 미서명/NOKEY/실패는 차단한다. gpgcheck를 끄지 않는다.

PostgreSQL 16과 OS 의존성을 제공할 승인 내부 repo도 준비하고 dnf repolist로 ID를 확인한다.
installer 내부 추가 설치에는 bootstrap의 DNF 인자가 전달되지 않으므로 시스템 전체의 활성 repo도 승인된 내부/반입 저장소로 제한한다.
전체 번들 수집은 [다운로드·검증 상세](../docs/installation/OFFLINE_INSTALLATION.md)를 참고한다.

## 5. 입력 작성

속성 전체 설명은 [server.json 속성](REFERENCE.md#serverjson-속성-설명)과 [Agent JSON 속성·설치](REFERENCE.md#agent-설치인증서-등록)를 참고한다.

```sh
chmod 600 bootstrap/config/server/server_active.json
```

**명령 실행 전에** bootstrap/config/server/server_active.json을 직접 편집한다. 복사 단계는 없다.
이 JSON이 설치·설정 생성의 입력 원본이다. 별도 .tmpl 파일 없이 실행기가 JSON 값과 기본 운영 정책으로 실제 Foreman/OpenVox answers와 Agent puppet.conf를 생성한다. --config는 준비된 JSON을 읽는 옵션이며 입력 파일을 생성하지 않는다.

| 입력 | 채울 값 |
| --- | --- |
| os | rocky / 9 / x86_64 유지 |
| host_fqdn | {host_name}.host.internal. 대상 서버의 hostname -s로 치환 |
| puppet_certname | 두 관리 서버가 공유할 leaf 신원. 현재 공통 서비스 DNS |
| server_certificate_sans | 공유 leaf에 필요한 실제 두 서버 FQDN. 현재 server1/server2 예시를 확인·수정 |
| foreman_fqdn·foreman_service_fqdn·puppet_fqdn·ca_fqdn | 공통 foreman.zootopia.test.internal 사용. 경로는 NLB listener/TG로 분리 |
| ca_port | 28140 — NLB CA listener. backend는8140 유지 |
| repositories | mode=existing, local_id=foreman-import 유지. enabled_ids에 이 ID와 승인 OS/DB repo ID 입력. RPM 위치는 bootstrap/packages/rpm으로 자동 선택 |
| 패키지 버전 | 이 파일에 쓰지 않음. config/version.json의 server/agent/database에서 관리 |
| service_tls_paths | 실제 적용되는 내부 인증서 사본 디렉터리. 기본 foreman_directory=/etc/pki/tls, proxy_directory=/etc/foreman-proxy |
| directory_reference | 참고용 서비스별 Linux 기본 경로. 스크립트가 읽지 않으며 수정해도 설치 경로를 바꾸지 않음 |
| ca_mode | 두 파일 모두 내장 CA 방식의 기존 선택값 internal_primary 유지 |
| ca_enabled | Active true / Standby false. 현재 Standby는 설정 계획·패키지 준비 범위 |

null/빈 목록은 필요한 단계의 apply를 막는다. 내장 CA/서버 인증서는 ca-init 단계에서 생성되며 configure 전에 반드시 준비돼야 한다.
host_name 패턴은 대상 서버에서만 치환하며 hostname -f가 생성된 FQDN과 일치해야 한다. OS hostname·DNS는 자동 변경하지 않는다. 이름 공통화가 Server2·RDS·Standby 설치 지원을 추가한 것은 아니다. [공통 서버 신원](REFERENCE.md#서버별-fqdn을-공통-json에서-생성)을 참고한다.
ca-init의 서버 인증서 SAN에는 host·Foreman·내부 서비스·Puppet·CA DNS를 포함한다. ACM 개인키를 복사해 사용하는 절차가 아니다.
PostgreSQL 16 AppStream 제공·기존 module/DB 충돌을 확인한다. 스크립트는 module 전환이나 DB 재초기화를 자동 수행하지 않는다.

## 6. 패키지 설치

**로컬 저장소 준비 → Java → OpenVox → Foreman 순서**다. 먼저 반입 파일의 검증 계획을 확인한다.

```sh
bash bootstrap/server/repo.sh
```

관리 서버의 repo/install/CA/config 명령은 모두 bootstrap/config/server/server_active.json을 기본 입력으로 읽는다. 다른 입력이면 --config 경로를 명시한다. 기존 파일은 자동 생성하거나 덮어쓰지 않는다.
기본은 plan이며 아무것도 설치하지 않는다. unresolved가 비었는지 확인한 뒤 root로 적용한다.

```sh
bash bootstrap/server/repo.sh --apply
```

config/keys/*.fingerprint의 승인 주 지문을 반입 공개키와 대조하고 RPM 키 DB에 등록한 뒤, RPM 서명·CPU를 검사한다.
성공하면 /etc/yum.repos.d/foreman-import.repo를 file:// 경로·gpgcheck=1로 작성한다.
이 단계는 다운로드·createrepo_c·제품 설치를 하지 않는다. 잘못된 의존성/OS 버전까지 보증하지 않으므로 설치 트랜잭션 검토가 필요하다.
OS/Java RPM은 승인된 OS 키도 RPM 키 DB에 준비해야 한다. 별도 서명자가 있으면 승인된 키를 먼저 검증·등록한다.

관리 서버는 server/의 repo.sh·openvox-install.sh·foreman-install.sh·ca-init.sh·configure.sh만 사용한다.
중복 실행 이름과 외부 저장소 템플릿은 제거했다. Agent는 반입 파일을 직접 설치하며 [Agent 상세](REFERENCE.md#agent-설치인증서-등록)를 따른다.
제품 저장소는 file://로 고정하며 enabled_ids의 추가 OS/DB repo는 승인된 내부 저장소인지 확인한다.

Java는 승인된 활성 저장소만 남긴 상태에서 아래 조회·트랜잭션 검토를 수행한다. 아직 설치하지 않는 명령이다.

```sh
dnf --showduplicates list java-21-openjdk-headless
dnf --assumeno install java-21-openjdk-headless
```

21 계열·최소 21.0.13 기준과 서명·전체 VERSION-RELEASE·의존성을 확인한 뒤 승인한 **정확한 버전**으로 DNF 설치한다.
기준 버전이 저장소에 없으면 기존 낮은 버전을 설치하고 넘어가지 않는다. Java RPM과 관련 OS 의존성은 모두 보안 관리 대상이다.
현재 bootstrap은 이 Java 선택/설치 단계를 자동 실행하지 않는다.

이어서 아래 명령도 plan으로 보고 단계별로 --apply를 붙인다. 한꺼번에 자동 실행하지 않는다.

```sh
bash bootstrap/server/openvox-install.sh
bash bootstrap/server/foreman-install.sh
```

install 단계는 모든 repo를 끈 뒤 enabled_ids만 허용하고 서명 검사를 강제한다.
OpenVox를 먼저 설치해 config가 쓰는 **Agent 내장 Ruby**를 확보한다. 별도 Ruby·Python을 수동 빌드하지 않는다.
Foreman·Proxy가 쓰는 OS Ruby/Gem은 RPM 의존성으로 함께 준비한다.

## 7. Java 실행 경로 확인

Java는 RPM이 표준 위치에 설치하므로 /opt/java에 수동 압축 해제하지 않는다.

```sh
rpm -q java-21-openjdk-headless
rpm -ql java-21-openjdk-headless | grep '/bin/java$'
java -version
```

패키지가 설치한 실제 Java 21 실행 경로를 확인한 뒤 `/etc/sysconfig/puppetserver`의 JAVA_BIN에 지정한다.
기존 JVM 옵션은 보존한다. 경로를 추측하거나 shell PATH만으로 서비스의 Java가 바뀌었다고 판단하지 않는다.
CA 초기화·서비스 실행 전에 이 값을 준비하고, installer 재실행 후에도 유지되는지 확인한다.
JAVA_BIN 지정은 아직 수동 단계다. Java는 관리 서버의 OpenVox Server에 필요하고 **Agent만 설치하는 대상 노드에는 필요 없다.**
업데이트·21→25 전환·실제 프로세스 확인은 [런타임 상세](REFERENCE.md#java와-런타임-관리)를 따른다.

## 8. CA 초기화와 서비스 설정

다음도 먼저 plan으로 확인하고, 필요한 조건을 충족한 뒤 각 명령에 --apply를 붙인다.

```sh
bash bootstrap/server/ca-init.sh
bash bootstrap/server/configure.sh
```

최초 CA 초기화 시 puppetserver는 중지 상태여야 한다. 기존 CA가 있으면 재생성하지 않는다.
생성된 CA 전체 상태를 즉시 일관성 있게 백업하고 지문을 기록한다. 불완전한 상태는 초기화로 덮지 않고 복구한다.
configure는 Foreman/OpenVox/Proxy native answers를 함께 적용한다.
installer 재실행 뒤에도 JAVA_BIN이 유지되는지 확인한다. 현재 실행기는 최초 Server1·로컬 DB 범위다.

## 9. 설치 완료 확인과 운영 전환

- Foreman 웹 로그인·DB 연결·Smart Proxy의 Puppet/CA 기능 확인
- 웹 NLB TLS443→HTTP80의 HTTPS 인식·프록시 헤더·리다이렉트 검증. 현재 자동 설정 미완료
- 내부 TCP7443→HTTPS443의 인증서·ENC/Facts/Report, Agent TCP8140, CA 전용28140→서버8140 경로 검증
- 테스트 Agent 1대 등록 → CSR 확인/승인 → 실제 첫 적용 → Report 확인 → 두 번째 무변경 성공
- 정기 Agent 실행과 분산 설정은 별도 활성화·검증. 등록 성공/포트 health만으로 설치 완료 처리하지 않음
- 코드 배포 commit·전체 패키지/Java 빌드·설정·DB/CA 백업과 복구 기준 기록

이후에는 [운영·관리 안내](../docs/operations/README.md)를 따른다.

## CA 설치 범위와 후속 구성

현재 bootstrap은 관리 Server1에 공동 배치하는 최초 내장 CA 구성을 대상으로 한다. EFS 마운트·CA2 비활성 Standby·전환 스크립트·전용 CA 서버 설치를 자동 수행하지 않는다.
Server1용 ca-init/configure를 CA2 승격에 그대로 재실행하지 않는다. 기존 CA 승계 시 새 CA를 생성하지 않는다. 관리 서버는 공유 leaf 신원·개인키를 사용하며 host_fqdn은 각 서버 이름으로 유지한다.
전용 CA는 추후 분리한다. EFS 검증·fencing·SSH 활성화/직접 검증·CA TG 변경과 SSM 없는 자동화 계획은 [장애 대응](../docs/operations/FAILURE_RUNBOOK.md)을 따른다.

## 플랫폼별 Agent 설정 파일

대상 노드 설치 입력은 `bootstrap/config/agent/{OS}-{버전}-{아키텍처}.json`을 선택해 install.sh와 config.sh 양쪽에 --config로 전달한다.
파일 목록·버전 예외·노드별 입력은 [플랫폼별 Agent JSON 선택](REFERENCE.md#플랫폼별-agent-json-선택)을 따른다. 중복 agent.json은 제거했으며 Agent 설치·설정에는 --config가 필수다.

## JSON에서 제거한 파일 위치 입력

관리 서버·플랫폼별 Agent 입력에는 repository_keys·repository_key_files·packages·repositories.local_path를 쓰지 않는다.
관리 서버 RPM은 bootstrap/packages/rpm, Agent 번들은 bootstrap/packages/agent/<OS>-<버전>-<아키텍처>, 공개키는 bootstrap/config/keys에서 자동으로 찾는다.
승인 지문은 config/keys/<제품>.fingerprint, 승인 번들 해시는 config/agent/<플랫폼>.manifest.sha256에서 읽는다. 파일 위치 생략은 서명·무결성 검증 생략을 뜻하지 않는다.
이전 JSON의 명시적 경로·검증값은 호환용으로 지원하며 새 파일과 자동으로 병합하지 않는다. 자세한 준비 방법은 [설치 상세](REFERENCE.md#고정-파일-위치와-검증값)와 [키 안내](config/keys/README.md)를 따른다.

## 이전 config 배치에서 업데이트할 때

관리 서버 기본 입력은 config/server.json에서 config/server/server_active.json으로 이동했다. 서버 전용 패키지 이름 목록도 config/server/package-lists/로 모았다.
기존 사용자 수정본은 백업·대조해 새 경로로 이관한다. Agent의 중복 config/agent.json은 제거했으므로 플랫폼 JSON을 --config로 명시한다.
기존 private JSON은 임의 경로에 보관해 --config로 직접 지정할 수 있다. 자동 탐색·자동 병합은 하지 않는다. [config 구조 안내](config/README.md)를 참고한다.

## CA 역할별 입력과 현재 제약

최초 구축은 config/server/server_active.json을 사용한다. 후속 Standby 준비에는 config/server/server_standby.json을 --config로 지정한다.
파일 이름이 아닌 ca_enabled Boolean으로 CA 역할을 정한다. ca_mode는 내장 CA 방식의 기존 선택값을 유지한다.
Standby ca-init와 전체 configure --apply는 차단한다. 현재 생성 설정의 DB는 여전히 로컬 DB이므로 Standby에 그대로 적용해 두 DB를 만들지 않는다. RDS·EFS/공유 leaf·CA 비활성 서비스 전환을 구현/검증한 뒤 HA 설치를 진행한다.
공유 인증서 SAN에 실제 두 서버 이름을 포함해야 하며 단일 Active/fencing·TG 전환은 별도 절차다. [설정 구조 안내](config/README.md)를 따른다.

## 버전 기준 파일

[config/version.json](config/version.json)이 서버·Agent·PostgreSQL/RDS·Java의 공통 버전 기준이다. 상세 구조와 해석은 [공통 버전 관리](REFERENCE.md#공통-버전-관리)를 따른다.
PostgreSQL은 로컬과 RDS를 major16으로 맞추고, 실제 이전 시 대상 리전에서 제공되는 16.x minor가 원본보다 오래되지 않도록 확인한다. PostgreSQL 설치와 DB 이전을 동시에 major 업그레이드 작업으로 만들지 않는다.
