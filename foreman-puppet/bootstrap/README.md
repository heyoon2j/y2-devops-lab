# 설치 시작 안내

**관리 서버 최초 구축은 이 문서 한 곳의 순서로 진행한다.** 관리 서버는 Rocky Linux 9 x86_64,
NLB + Server1 + 로컬 PostgreSQL 구성이다. 설치 후 작업은 [운영·관리 안내](../docs/operations/README.md)에서 시작한다.
실제 서버 설치·통합은 아직 미검증이며 plan 테스트 통과와 구분한다.

## 1. 패키지 준비

서버에서 받을 수 있는 승인 저장소는 직접 사용하고, 나머지는 외부에서 의존성까지 받아 반입한다.
PostgreSQL만 내부 조회 가능하다고 확인했으며 **16.x 제공 여부는 확인 필요**하다.
외부 다운로드 작업만 다른 AI에게 맡길 때는 [맥북 요청서](../docs/installation/MACOS_RPM_BUNDLE_AI_REQUEST.md)를 전달한다.

### 설치할 패키지

**설치 준비 버전 기준 (2026-12-10 갱신)**. 관리 서버는 Rocky Linux 9 x86_64이며 아래 조합으로 준비한다.
선택 버전과 전체 패키지 릴리스/Java 빌드는 구분한다. 현재 표는 최신 버전이나 실기 통합 검증 완료를 뜻하지 않는다.

| 구성 요소·패키지명 | 역할 | 준비할 버전 | 준비 방법 |
| --- | --- | --- | --- |
| `foreman` | 웹·API·노드 관리 | **5.0.1** — RPM release는 받은 파일 확인 | 외부 다운로드·반입 |
| `foreman-installer` | 설치·설정 도구 | **5.0.1-1.el9** | 외부 다운로드·반입 |
| `foreman-proxy` | Smart Proxy | **5.0.1-1.el9** | 외부 다운로드·반입 |
| `rubygem-foreman_puppet` | Foreman Puppet 플러그인 | **11.2.1** — RPM release 미확인 | 외부 다운로드·반입 |
| `openvox-server` | Catalog 생성·Agent 통신·내장 CA | **9.2.0** — RPM release는 받은 파일 확인 | 외부 다운로드·반입 |
| `openvox-agent` | 관리 서버 런타임·Agent | **9.4.0** — RPM release는 받은 파일 확인 | 외부 다운로드·반입 |
| `postgresql-server` | 로컬 DB | **16.x AppStream** — patch/release 미확정 | 내부 저장소 조회 가능, 16.x 여부 확인 필요 |
| `java-21-openjdk-headless` | OpenVox Server용 Java 런타임 | **21 LTS, 최소 21.0.13 이상** — 실제 RPM release 미확정 | Rocky 9 x86_64 RPM·의존성 반입 또는 승인 내부 repo |

이름의 `_`와 `-`를 그대로 사용한다. `foreman_puppet`은 플러그인 이름이며 위 표는 RPM 이름이다.
Ubuntu의 `ruby-foreman-puppet`·`postgresql-16`, PGDG의 `postgresql16-server`와 혼용하지 않는다.
installer·Proxy의 5.0.1-1.el9.noarch RPM은 [공식 목록](https://yum.theforeman.org/latest/el9/x86_64/)에서 확인한 값이다.
플러그인은 [Foreman 5.0 공식 패키징 정의](https://github.com/theforeman/foreman-packaging/blob/rpm/5.0/packages/plugins/rubygem-foreman_puppet/rubygem-foreman_puppet.spec)의 **11.2.1 / Foreman >= 5.0**을 반영했다. 이전 10.1.3 후보를 대체한다. 배포 RPM의 전체 release·서명·실기 통합은 별도 확인한다.
Foreman·OpenVox의 정확한 RPM release와 DB patch는 실제 받은 파일/승인 저장소에서 확인해 입력의 핀을 채운다.
입력 JSON의 package_versions에는 위 표의 축약 숫자가 아니라 받은 RPM의 정확한 VERSION-RELEASE를 적는다.
입력 예제의 null은 실제 반입 파일로 채우기 위한 자리이며 버전 자동 선택을 뜻하지 않는다. Java는 현재 JSON의 package_versions에 넣지 않고 아래 별도 DNF 단계에서 검증·설치한다. 설치 실행기가 Java 버전을 자동 고정하지 않는다.
저장소의 최신 후보로 버전을 자동 변경하지 않는다. 제품 목록과 버전은 확인 후 입력 JSON에 관리자가 지정한다.

대상 노드에는 Agent와 의존성만 필요하다. 대상 OS/CPU별 번들은 [14개 조합 표](../docs/installation/OS_COMPATIBILITY.md#대상-agent-다운로드-목록)를 따르고 관리 서버 번들과 분리한다.

## 2. 서버에 올릴 파일

**폴더 구조를 새로 설계할 필요는 없다. 아래 한 묶음을 만들어 서버에 복사하면 된다.**
`foreman-setup`은 우리가 정한 반입 폴더 이름이지 설치 프로그램이나 제품 이름이 아니다.

### 맥북에서 준비할 묶음

Finder에서 foreman-setup 폴더를 만들고, 그 안에 rpm-repo·keys·manifests 폴더를 만든다.
foreman-puppet은 빈 폴더를 새로 만드는 것이 아니라 저장소에서 기존 폴더 전체를 복사한다.

```text
foreman-setup/                      # 통째로 서버의 /opt/foreman-setup 에 복사
├── foreman-puppet/                 # Git 저장소 안의 foreman-puppet 폴더 전체를 그대로 복사
│   ├── bootstrap/                 # 이 안의 server/*.sh만 떼어내지 않음
│   ├── scripts/
│   └── ...                        # config·lib·data·site-modules 등 원래 구조 유지
├── rpm-repo/                       # 받은 관리 서버용 RPM 전부 + 필요한 의존성
│   ├── foreman-….rpm
│   ├── foreman-installer-….rpm
│   ├── foreman-proxy-….rpm
│   ├── rubygem-foreman_puppet-….rpm
│   ├── openvox-server-….rpm
│   ├── openvox-agent-….rpm         # Rocky 9 x86_64용
│   ├── java-21-openjdk-headless-….rpm
│   ├── 기타 의존성 RPM들
│   └── repodata/                  # 없으면 4번에서 생성
├── keys/                          # 검증할 GPG 공개키. 서버/노드 인증서가 아님
│   ├── foreman.asc                # 예시 이름. 실제 서명 키 사용
│   └── openvox.asc                # OS/Java·사내 서명 키도 필요하면 포함
└── manifests/                     # 파일 목록·정확한 버전·출처·해시 기록
```

| 받은 파일 | 넣을 곳 |
| --- | --- |
| Foreman·installer·Proxy·플러그인·OpenVox Server/Agent·Java와 의존성 `.rpm` | `foreman-setup/rpm-repo/` |
| 공식 GPG 공개키 | `foreman-setup/keys/` |
| SHA256SUMS·패키지 버전 목록 | `foreman-setup/manifests/` 또는 번들에서 정한 원래 상대 경로 유지 |
| 저장소의 `foreman-puppet/` 폴더 | `foreman-setup/foreman-puppet/` |
| 다른 OS/CPU용 Agent RPM·Ubuntu DEB | 이 관리 서버용 묶음과 별도 보관. 여기서는 설치하지 않음 |
| `openvox9-release` 같은 release RPM | 제품 본체가 아님. existing/local repo 방식에는 필수 아님 |

파일명의 `…`는 설명용이다. 실제 받은 파일명은 그대로 둔다. 상위 y2-devops-lab 전체가 아니라 **그 안의 foreman-puppet 폴더**를 복사한다.
Java는 RPM 방식으로 결정했으므로 별도의 java/·tar.gz·/opt/java 디렉터리는 만들지 않는다.

### 서버에서의 최종 위치

위 묶음을 사내 반입/SFTP 등 허용된 방법으로 올려 최종 경로가 다음이 되게 한다.

```text
/opt/foreman-setup/foreman-puppet/bootstrap/server/foreman-install.sh
/opt/foreman-setup/rpm-repo/받은파일.rpm
/opt/foreman-setup/keys/foreman.asc
```

폴더가 한 단계 더 중첩되지 않았는지 확인한다. 이후 명령은 아래 위치에서 실행한다.

```sh
cd /opt/foreman-setup/foreman-puppet
ls bootstrap/server/foreman-install.sh
ls /opt/foreman-setup/rpm-repo/*.rpm
```

실제 설정 입력은 5번에서 `/root/foreman-server.json`으로 만든다. **지금 빈 JSON을 만들 필요는 없다.**
내부 HTTPS용 CA 인증서·서버 인증서·개인키는 config 단계 전에 별도 보안 경로에 준비한다.
GPG 키는 패키지 검증용이고 이 서비스 인증서와 다르다. 개인키·PAT·비밀번호는 공통 번들이나 Git에 넣지 않는다.
Agent↔OpenVox 내장 CA와 NLB ACM도 별개다. `tls.*`에는 내부 Foreman 서비스용 파일 경로를 넣는다.

## 3. 사전 점검

아래 명령은 **관리 대상 EC2**에서 프로젝트 루트로 이동한 뒤 실행한다. 로컬 맥북에서 --apply를 실행하지 않는다.

```sh
cd /opt/foreman-setup/foreman-puppet
bash scripts/collect-offline-platform.sh > /root/platform-report.txt
bash scripts/server-preflight.sh --help
```

preflight에는 실제 host/Foreman/Puppet/CA/내부 서비스 FQDN 5개를 전달한다.
OS·CPU·사양·DNS·기존 80/443/8140/8443/5432 충돌을 확인한다. 기존 서비스가 있으면 덮어쓰지 않는다.
[NLB 설정](../docs/installation/NLB_CONFIGURATION.md)의 DNS·경로·SG도 준비한다. preflight는 AWS/NLB/TLS를 검증하지 않는다.
Bash·jq·GPG·OpenSSL·coreutils·util-linux·RPM·DNF 등 실행기에 필요한 사전 도구와 누락 의존성은 승인 저장소/반입 번들로 준비한다.

## 4. 반입 파일 검증과 로컬 저장소

1. 해시 목록 기준 경로에서 `sha256sum -c SHA256SUMS`로 무결성을 확인한다. 출처·GPG 주 지문도 별도로 대조한다.
2. 별도 대조한 GPG 공개키를 승인된 RPM 키 DB에 등록한 후 RPM 서명을 검사한다. NOKEY/미서명/실패를 성공으로 취급하지 않는다.
   미서명 RPM이면 승인된 공급·사내 서명 방식을 준비하며 스크립트의 gpgcheck를 끄지 않는다.
3. `rpm-repo/repodata/`가 없으면 createrepo_c가 있는 다운로드 환경 또는 준비된 서버에서 `createrepo_c /opt/foreman-setup/rpm-repo`로 생성한다. 다운로드 환경에서는 그 환경의 실제 폴더 경로를 사용한다. module 패키지가 있으면 module metadata도 보존한다.
4. 아래처럼 **실제 경로에 맞춘** 로컬 repo 파일을 `/etc/yum.repos.d/foreman-import.repo`에 준비한다.

```ini
[foreman-import]
name=Approved imported packages
baseurl=file:///opt/foreman-setup/rpm-repo
enabled=1
gpgcheck=1
gpgkey=file:///opt/foreman-setup/keys/foreman.asc
       file:///opt/foreman-setup/keys/openvox.asc
```

공개키 파일명은 예시다. 반입 RPM의 실제 서명자에 맞춘다. 사내 재서명 패키지면 승인된 사내 키/지문을 사용한다.
PostgreSQL 16과 OS 의존성을 제공할 기존 내부 repo도 준비하고 `dnf repolist`로 실제 ID를 확인한다.
installer의 추가 설치에도 접근 불가 외부 repo가 끼지 않도록 활성 repo를 승인된 내부/반입 저장소로 제한한다.
전체 번들 수집·DEB와 RPM의 차이는 [다운로드·검증 상세](../docs/installation/OFFLINE_INSTALLATION.md)에서 참고한다.

## 5. 입력 작성

```sh
cp bootstrap/examples/server-rocky9.json /root/foreman-server.json
```

**명령 실행 전에** 복사한 JSON을 편집한다. --config는 이 파일을 읽는 옵션이며 파일을 생성하지 않는다.

| 입력 | 채울 값 |
| --- | --- |
| os | rocky / 9 / x86_64 유지 |
| host_fqdn·puppet_certname | 실제 Server1의 신원. 최초 CA 구성에서는 서로 동일 |
| foreman_fqdn·foreman_service_fqdn·puppet_fqdn·ca_fqdn | 웹·내부 연동·Agent·활성 CA의 실제 DNS 이름 |
| repositories | mode=existing 유지. enabled_ids에는 foreman-import와 승인된 OS/DB repo ID 모두 입력 |
| repository_key_files | 실제 Foreman/OpenVox 검증 공개키 절대 경로 |
| repository_keys | 별도 확인한 주 키의 40자리 지문. 예제 값도 실제 반입 키와 대조 |
| package_versions | 각 RPM의 정확한 VERSION-RELEASE. 플러그인은 rubygem-foreman_puppet 키 사용 |
| tls | 내부 서비스 CA·host cert·private key의 실제 파일 경로 |
| ca_mode | 최초 Server1은 internal_primary 유지 |

null/빈 목록은 필요한 단계의 apply를 막는다. 인증서 파일이 없어도 패키지 단계는 검토할 수 있지만 config 전에 준비해야 한다.
내부 인증서 SAN에는 host_fqdn과 foreman_service_fqdn이 필요하다. ACM 개인키를 복사해 사용하는 절차가 아니다.
PostgreSQL 16 AppStream 제공·기존 module/DB 충돌을 확인한다. 스크립트는 module 전환이나 DB 재초기화를 자동 수행하지 않는다.

## 6. 패키지 설치

**GPG 키 → Java → OpenVox → Foreman 순서**다. 먼저 키 등록 계획을 확인한다.

```sh
bash bootstrap/server/foreman-repo.sh --config /root/foreman-server.json
bash bootstrap/server/openvox-repo.sh --config /root/foreman-server.json
```

기본은 plan이다. unresolved와 동작을 확인한 뒤 그 단계에만 --apply를 붙여 root로 적용한다.
existing repo 단계는 GPG 키 검증·등록만 하고 4번의 repo 파일은 만들지 않는다.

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
bash bootstrap/server/openvox-install.sh --config /root/foreman-server.json
bash bootstrap/server/foreman-install.sh --config /root/foreman-server.json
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
bash bootstrap/server/ca-init.sh --config /root/foreman-server.json
bash bootstrap/server/configure.sh --config /root/foreman-server.json
```

최초 CA 초기화 시 puppetserver는 중지 상태여야 한다. 기존 CA가 있으면 재생성하지 않는다.
생성된 CA 전체 상태를 즉시 일관성 있게 백업하고 지문을 기록한다. 불완전한 상태는 초기화로 덮지 않고 복구한다.
configure는 Foreman/OpenVox/Proxy native answers를 함께 적용한다. foreman-config/openvox-config를 별도로 반복할 필요가 없다.
installer 재실행 뒤에도 JAVA_BIN이 유지되는지 확인한다. 현재 실행기는 최초 Server1·로컬 DB 범위다.

## 9. 설치 완료 확인과 운영 전환

- Foreman 웹 로그인·DB 연결·Smart Proxy의 Puppet/CA 기능 확인
- 웹 NLB TLS443→HTTP80의 HTTPS 인식·프록시 헤더·리다이렉트 검증. 현재 자동 설정 미완료
- 내부 TCP7443→HTTPS443의 인증서·ENC/Facts/Report, Agent TCP8140, CA 전용8140 경로 검증
- 테스트 Agent 1대 등록 → CSR 확인/승인 → 실제 첫 적용 → Report 확인 → 두 번째 무변경 성공
- 정기 Agent 실행과 분산 설정은 별도 활성화·검증. 등록 성공/포트 health만으로 설치 완료 처리하지 않음
- 코드 배포 commit·전체 패키지/Java 빌드·설정·DB/CA 백업과 복구 기준 기록

이후에는 [운영·관리 안내](../docs/operations/README.md)를 따른다.
