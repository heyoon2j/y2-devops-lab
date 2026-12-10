# 설치 상세 참고

처음 설치할 때는 [설치 시작 안내](README.md)를 먼저 읽는다. 이 문서는 입력 검증·템플릿·운영 주의사항의 상세 참고다.

폐쇄망 환경이므로 [오프라인 설치 준비](../docs/installation/OFFLINE_INSTALLATION.md)를 먼저 따른다. 폐쇄망에서는 existing 저장소 모드와 로컬 GPG 키를 지정한다.

> **관리 서버 현황:** 관리 서버 전환 목표는 Rocky Linux 9 x86_64다. Foreman·플러그인·Smart Proxy·OpenVox Server·PostgreSQL의 이 조합 지원 및 패키지 제공은 아직 검증하지 않았다. bootstrap·설정·사전 점검은 Rocky 9 x86_64 입력을 처리한다. 기존 server.json은 Ubuntu 예제로 보존하며 Rocky는 server-rocky9.json을 사용한다. 실제 RPM 제공·설치는 미검증이다. Agent 지원 표와 관리 서버 설치 지원은 별개다.

설정 원본과 실행 단계를 분리한다. 기본 실행은 변경 없는 JSON 계획 출력이며 --apply를 명시해야
실제 대상에서 적용한다. 이 저장소에서 실제 EC2·NLB·DB·CA를 생성하거나 서비스를 실행하지 않았다.

## 구성과 런타임

```text
bootstrap/
├── config/
│   ├── repos/apt/                       # Ubuntu deb822 .sources 원본
│   ├── repos/yum/                       # Rocky/Amazon Linux .repo 원본
│   ├── server/foreman.answers.yaml.tmpl  # 내부 HTTPS·로컬 PostgreSQL
│   ├── server/openvox.answers.yaml.tmpl  # 내장 CA·Compiler·Proxy·연동
│   ├── agent/puppet.conf.tmpl            # Agent 접속·실행 설정, 인증서는 기본 SSL 경로
│   ├── packages/                        # 설치할 패키지 목록
│   └── versions.json                    # upstream 기준 버전
├── server/
│   ├── foreman-repo.sh / openvox-repo.sh
│   ├── openvox-install.sh / foreman-install.sh
│   ├── ca-init.sh                       # 명시적인 최초 CA 초기화/기존 완전한 CA 검증
│   └── configure.sh                     # 두 answers를 함께 적용
│       # foreman-config.sh와 openvox-config.sh도 같은 전체 구성의 호환 진입점
├── agent/repo.sh / install.sh / config.sh
├── user-data/                           # cloud-init·직접 API 호출 Bash 함수·독립 Go 구현
├── examples/                            # 비밀값 없는 입력
└── lib/
    ├── bootstrap.sh                     # Bash+jq: 저장소·패키지 단계 및 진입점
    └── configure.rb                     # OpenVox의 Ruby 표준 라이브러리: 설정·CA 처리
```

**Python/PyYAML은 사용하지 않는다.** 초기 repo/install에는 Bash·jq·curl·GnuPG·OpenSSL·coreutils(timeout)·
flock·OS 패키지 관리자가 필요하다. 이 도구는 이미지/초기 준비에서 설치한다.
config/ca-init는 먼저 설치한 openvox-agent의 /opt/puppetlabs/puppet/bin/ruby를 사용한다.
시스템 Ruby가 있으면 대체 실행도 가능하지만 대상 노드에 별도 Ruby 버전 관리 체계를 만들지 않는다.
FOREMAN_BOOTSTRAP_RUBY는 격리 테스트/관리 작업에서 실행 경로를 명시하는 옵션이다.
서버 answers는 YAML(Psych), JSON, INI 처리에 Ruby 표준 라이브러리만 사용한다.

기존 Ubuntu 서버 예제는 Ubuntu 24.04 x86_64, Foreman 5.0.1/OpenVox Server 9.2.0/Agent 9.4.0/로컬 PostgreSQL 16 예제 기준이다. Rocky 9 x86_64는 별도 입력과 RPM 분기를 사용하며 실제 지원·패키지 검증은 필요하다.
Agent는 Ubuntu 22/24/26, Rocky 8/9, AL2023의 x86_64/aarch64에 9.4.0, AL2만 8.33.0을 사용한다.
지원 입력과 실제 OS 설치·Foreman/OpenVox 9 통합 검증은 다르며 후자는 아직 미검증이다.
단계별 인프라는 [개발·운영 계획](../docs/installation/PHASED_ROLLOUT.md)을 따른다.

## 입력 준비

examples의 JSON을 저장소 밖으로 복사하거나 별도로 Git 추적을 제외한 작업 경로에 둔다.
null은 미정 값이며 필요한 단계의 --apply를 차단한다. 비밀키·PAT·비밀번호는 입력에 넣지 않는다.

### 입력 파일은 언제 만드는가?

**설치 명령 실행 전에 관리자가 예시를 복사해 직접 만든다.** --config는 파일 생성 옵션이 아니라
이미 만든 JSON을 읽는 옵션이다. .tmpl 파일도 입력 화면이 아니며 JSON 값을 치환할 설정 원본이다.

```text
examples/server.json — 기본 구조·미정 null이 있는 예시
        ↓ 최초에 복사
local/server.json — 관리자가 실제 값을 입력하는 파일(Git 제외)
        ↓ --config로 전달
실행기가 .tmpl의 변수를 치환해 계획 출력
        ↓ 같은 명령에 --apply 지정
대상 서버의 설정·패키지에 적용
```

관리 서버에 프로젝트 파일을 준비한 다음 실행한다. 아래 /path/to는 실제 저장소 경로로 바꾼다.
최초 복사 예시이며 입력 파일이 이미 있으면 덮어쓰지 말고 기존 파일을 편집한다.

```sh
cd /path/to/y2-devops-lab/foreman-puppet
mkdir -p bootstrap/local
cp bootstrap/examples/server.json bootstrap/local/server.json
vi bootstrap/local/server.json
```

처음에는 OS·host_fqdn·Foreman 웹/내부 서비스/Puppet/CA 접속 이름·ca_mode·서버 내부용 인증서 경로·저장소 키 지문을
확인해 입력한다. 호스트 이름은 예시가 아닌 실제 값이어야 하고 인증서 파일은 대상 서버에 준비한다.
repo 단계는 해당 OS와 키 지문이 준비되면 실행할 수 있다. package_versions의 전체 revision을
아직 모르면 저장소 적용 후 조회해서 **같은 server.json을 다시 편집**한다. install/ca-init/configure
전에 해당 단계의 필수 값이 모두 준비되어야 한다. null이 있는 모든 단계가 한꺼번에 실행 가능한 것은 아니다.

각 단계는 기본 계획 출력의 unresolved를 먼저 확인한다. unresolved가 비어 있어도 실제 DNS·TLS·
NLB/SG·계정 권한 검증을 대체하지 않는다. 실제 적용은 대상 서버에서 sudo와 --apply로 실행한다.

```sh
# 저장소 등록 계획 → 입력 확인 후 실제 등록(예시)
bash bootstrap/server/foreman-repo.sh --config bootstrap/local/server.json
sudo bash bootstrap/server/foreman-repo.sh --config bootstrap/local/server.json --apply
bash bootstrap/server/openvox-repo.sh --config bootstrap/local/server.json
sudo bash bootstrap/server/openvox-repo.sh --config bootstrap/local/server.json --apply

# 새 저장소에서 실제 배포판 버전 조회 → 같은 입력 파일의 package_versions 수정
apt-cache policy foreman foreman-installer foreman-proxy ruby-foreman-puppet postgresql-16 openvox-agent openvox-server
vi bootstrap/local/server.json
```

그다음 아래 Server1 단계에서 OpenVox 설치 → Foreman 설치 → CA 초기화 → 설정 적용 순으로
계획/적용을 진행한다. config/ca-init 계획도 OpenVox Agent의 Ruby 설치 후 실행한다.
처음 입력한 파일을 단계마다 새로 복사하는 것이 아니라 **계속 같은 파일을 사용**한다.
개발·운영은 다른 서버에서 각자 입력 파일을 만들며 FQDN·인증서·CA 신원을 공유하지 않는다.

| 입력 | 의미 |
| --- | --- |
| os.id/version/architecture | 실제 대상 OS/버전/아키텍처, --apply에서 대조 |
| host_fqdn | 관리 VM hostname -f와 같은 고유 이름 |
| foreman_fqdn / foreman_service_fqdn / puppet_fqdn / ca_fqdn | 웹 443·내부 연동 7443·Agent 8140 NLB 이름과 단일 CA 이름 |
| puppet_certname | 최초 관리 서버에서 host_fqdn과 같아야 함 |
| ca_mode | 최초 관리 서버는 internal_primary만 지원. Server2/Standby는 후속 단계 |
| tls.ca_cert/host_cert/host_key | 서버 내부 HTTPS/서비스 인증용 CA·인증서·키 경로. NLB ACM 인증서와 별도 |
| certname | Agent 고유 이름, 이미지에서 인증서/개인키를 공유하지 않음 |
| puppet_environment | Agent 최초 코드 환경 development/production |
| puppet_ca_fingerprint | Agent 입력에만 사용. 신뢰할 별도 경로에서 확인한 CA SHA-256 지문(콜론 구분) |
| repository_keys | 저장소 서명키 primary fingerprint. Foreman 키의 실측값은 별도 확인 |
| package_versions | 저장소에서 조회한 전체 Version-Release 문자열. 배포판 revision을 추정하지 않음 |

NLB ACM 인증서의 SAN에는 foreman_fqdn을, 서버 내부용 인증서 SAN에는 host_fqdn과 foreman_service_fqdn(7443 접속 이름)을 포함한다. 필요한 웹/클라이언트 EKU·
서비스별 허용 목록·읽기 권한은 실제 PKI/설치 환경에서 추가 검증한다.
내장 CA 서버 인증서는 host_fqdn, puppet_fqdn, ca_fqdn을 포함하도록 초기화한다.
서버별 인증서와 CA 키를 구분하고 개발 CA를 운영에 복제하지 않는다.

배포판 전체 버전 확인 예시:

```sh
apt-cache policy foreman foreman-installer foreman-proxy ruby-foreman-puppet postgresql-16 openvox-agent openvox-server
# RPM 대상에서는 yum/dnf --showduplicates list openvox-agent
```

간접 의존성 전체의 snapshot을 제공하지 않는다. 실제 revision은 기록하고 보안 수정이 필요한 경우
개발 검증 후 갱신한다. 기존 Puppet 패키지를 암묵적으로 OpenVox로 교체하지 않는다.

## 개발/운영 Server1의 단계

아래는 **모두 계획 출력**이다. 입력과 공급 경로를 검증한 뒤 대상에서 필요한 명령에만 --apply를 붙인다.
같은 서버에서 각 적용 단계는 로컬 잠금으로 직렬 실행한다.

```sh
bash bootstrap/server/foreman-repo.sh --config bootstrap/local/server.json
bash bootstrap/server/openvox-repo.sh --config bootstrap/local/server.json
bash bootstrap/server/openvox-install.sh --config bootstrap/local/server.json
bash bootstrap/server/foreman-install.sh --config bootstrap/local/server.json
bash bootstrap/server/ca-init.sh --config bootstrap/local/server.json
bash bootstrap/server/configure.sh --config bootstrap/local/server.json
```

계획을 확인한 뒤 실제 적용 명령은 다음과 같다. 앞 절의 저장소 등록과 전체 버전 입력을 완료한 상태에서
각 단계의 계획/결과를 확인하며 한 줄씩 실행한다. 아래 명령을 로컬 작업 PC에서 실행하지 않는다.

```sh
sudo bash bootstrap/server/openvox-install.sh --config bootstrap/local/server.json --apply
sudo bash bootstrap/server/foreman-install.sh --config bootstrap/local/server.json --apply
sudo bash bootstrap/server/ca-init.sh --config bootstrap/local/server.json --apply
sudo bash bootstrap/server/configure.sh --config bootstrap/local/server.json --apply
```

OpenVox 패키지를 먼저 설치해 설정 처리와 Installer가 사용할 Ruby를 확보한다.
ca-init는 패키지 pin·실제 호스트·입력·서비스 중지 상태를 확인한 후 명시적인 초기화를 수행한다.
완전한 기존 CA는 검증만 하고 보존한다. 일부만 남은 CA·기존 외부 PKI SSL 상태·이전 CA 경로는
자동 초기화/변환하지 않고 중단한다. 일반 configure에는 CA setup 명령이 없다.
생성된 CA의 전체 상태를 즉시 암호화된 외부 저장소에 백업하고 지문을 별도 기록한다.

configure는 두 native answers 원본을 병합한다. 기존 비밀값·미관리 모듈 값은 보존하고 root 전용으로 백업한다.
기존 answers는 root 소유 0600이어야 하며 YAML 주석/서식은 재작성된다. 중복 키·템플릿 충돌은 거부한다.
설치된 Installer --full-help와 scenario의 answers 경로를 대조한다. 옵션 존재가 런타임 호환성 보장은 아니다.
기존 server_ca=false 설정은 자동으로 내장 CA로 전환하지 않는다.
Installer는 서비스 시작/변경을 할 수 있고, 출력은 /var/log/foreman-openvox-bootstrap의 root 전용 로그에 저장한다.
DB는 아직 localhost/db_manage=true이며 RDS 이전·Server2 설치는 별도 단계로 구현해야 한다.

내장 CA 발급은 autosign=false로 시작한다. Smart Proxy의 CA 기능을 켜되 자동 등록은 토큰 없이 수행하지 않는다.
설치 뒤 Proxy 등록·Puppet/CA 기능·Foreman 허용 목록·환경/Class API·ENC·Facts/Report를 실제 검증한다.
웹/API는 NLB TLS 443의 ACM → HTTP backend 80, 내부 연동은 TCP 7443 → backend 443을 사용한다. ENC/Facts/Report·Proxy 서비스 인증은
foreman_service_fqdn:7443의 NLB TCP passthrough로 연결하고 tls.* 자료를 사용한다. Proxy→Puppet API와 Agent는 내장 CA 신원을 사용한다.
ACM ARN은 [계획 입력](../server/dev.example.yaml)의 NLB 항목에 두며 이 설치 실행기가 AWS에 적용하지 않는다.
서버 내부용 인증서도 별도로 준비해야 한다. [ACM/내부 TLS](../docs/architecture/ACM_AND_BACKEND_TLS.md)를 따른다.
CA 자동 갱신은 이번 단계에서 활성화하지 않는다. 기본 유효기간·만료 감시와 수동 갱신/폐기를 준비하고
자동 갱신은 선택 버전에서 CA/Agent 동작·백업·CRL 반영까지 검증한 후 활성화한다.

## Agent 설치·인증서 등록

입력 파일은 **Agent를 설치할 대상 서버에서**, 최초 repo 명령 전에 만든다.
AL2는 agent.json 대신 agent-amzn2.json 예시를 복사한다.

```sh
cd /path/to/y2-devops-lab/foreman-puppet
mkdir -p bootstrap/local
cp bootstrap/examples/agent.json bootstrap/local/agent.json
vi bootstrap/local/agent.json
```

OS·puppet_fqdn·ca_fqdn·고유 certname·코드 환경·저장소 키 지문을 입력한다. 저장소 적용 후 실제
Agent 패키지 전체 버전을 조회해 같은 파일에 기록하고, config 단계 전 신뢰할 경로에서 확인한
내장 CA 지문도 입력한다. 각 단계의 계획을 확인한 뒤 실제 대상에서만 sudo와 --apply를 사용한다.


```sh
bash bootstrap/agent/repo.sh --config bootstrap/local/agent.json
bash bootstrap/agent/install.sh --config bootstrap/local/agent.json
bash bootstrap/agent/config.sh --config bootstrap/local/agent.json
```

Agent config는 puppet.conf만 배치한다. CSR 생성·승인·첫 apply·정기 서비스 시작은 자동 실행하지 않는다.
INI의 미관리 키/섹션은 보존하고 관리 키가 다른 섹션에 중복되면 거부한다. 주석/서식은 재작성된다.
이전 외부 PKI 경로(localcacert/hostcert/hostprivkey/ssldir) override가 있으면 전환 검토 전 중단한다.
기존 Agent CA 지문이나 기존 certname이 입력과 다르면 신원/신뢰를 자동 교체하지 않고 중단한다.

계획에 출력된 bootstrap_instructions.argv는 **다음에 수동 실행할 안내**이며 config --apply도 실행하지 않는다.
실제 설치된 Agent의 도움말과 CA 지문을 확인한 뒤 안내의 puppet ssl bootstrap --ca-fingerprint … --waitforcert 0을
실행한다. 서명 전 종료 오류는 CSR 대기일 수 있으며 전체 등록 성공으로 처리하지 않는다.
관리자가 Foreman 등록 호스트/고유 certname과 대조해 승인한 뒤 다시 bootstrap해 인증서를 받는다.
CA 개인키나 인증서 검증 우회, 모든 요청 무조건 자동 서명은 제공하지 않는다.
Agent 인증서 승인 API에 필요한 권한/Proxy 연동은 실제 설치에서 검증한다.

그 후 puppet agent --test --detailed-exitcodes의 0/2와 최신 Foreman Report를 확인하고 정기 실행을 활성화한다.
Foreman API용 PAT는 Agent mTLS를 대신하지 않으며 [등록 인증 설계](../docs/architecture/LOOKUP_AND_REGISTRATION.md)를 따른다.

## 중앙 파라미터와 이전 구성

Agent 입력의 deploy_env/team/dr_site/tls는 거부한다. 분류 파라미터는 Foreman에서 관리하고
examples/foreman-host.json은 등록 자동화의 논리 입력이며 현재 실행기의 JSON이나 실제 API 요청 형식은 아니다.
기존 Facts 파일은 자동 삭제하지 않는다. 중앙 파라미터/ENC 준비 후 옛 분류 키만 제거하고 다른 Facts는 보존한다.
기존 외부 CA나 Agent SSL 자료도 자동으로 삭제·재발급하지 않는다. [이전 기준](../docs/architecture/LOOKUP_AND_REGISTRATION.md)과
[장애 대응](../docs/operations/FAILURE_RUNBOOK.md)의 CA 신원·상태 보존을 따른다.

## user-data 최초 Foreman 등록

[user-data 등록 함수](../docs/installation/USER_DATA_REGISTRATION.md)는 설치 실행기와 별도로 사용한다.
Shell은 `bootstrap/user-data/register.sh`를 source한 뒤 접속·노드·분류 값을 인자로 전달해 `foreman_register`를 호출한다. PAYLOAD는 함수 안에서 생성한다.
Go는 접속·노드·분류 값을 Config에 채워 `RegisterForeman(ctx, cfg)`를 호출한다. 두 구현은 POST를 한 번만 보낸다.
입력 파일·plan/apply·Agent 설치는 등록 함수의 실행 조건이 아니다.
[전체 변수/호출 예시](examples/register.sh)를 기존 user-data에 통합한다.

## 검증과 한계

```sh
bundle exec ruby tests/bootstrap_test.rb
bash tests/registration_test.sh
```

테스트는 repo/install 계획에 Bash+jq, config 계획에 Ruby만 사용한다. 11개 wrapper, 7개 OS×2개 CPU,
AL2 예외·전체 버전 pin·미정 값·CA/manual approval 정책·신뢰 지문·기존 비밀값/INI 보존·시간 제한을 검증한다.
실제 키 다운로드·패키지 설치·CA 생성·인증서 등록·서비스·TLS·Foreman/OpenVox 9 통합은 실행하지 않는다.

APT는 --no-remove와 임시 policy-rc.d로 postinst 시작을 억제한다. 기존 policy-rc.d는 덮어쓰지 않는다.
RPM scriptlet은 공급 패키지 정책에 따르므로 최초 등록 전에 서비스 상태를 확인한다.
기존 *-bootstrap.list가 있으면 .sources와의 중복을 검토·이전하기 전 저장소 적용을 차단한다.
파일 단위 원자 교체를 사용하지만 전체 설치 rollback이나 운영 중 무중단 업그레이드를 보장하지 않는다.

근거: [Foreman Installer](https://theforeman.org/manuals/5.0/index.html),
[OpenVox CA 초기화 예](https://theforeman.github.io/foreman-infra/bootstrap/),
[OpenVox Agent SSL bootstrap](https://docs.openvoxproject.org/openvox/9.x/man/ssl.html).

1단계부터 foreman_service_fqdn을 서버 입력 JSON에 지정하고 backend 인증서 SAN에도 포함한다.
동일 NLB의 7443 TCP Target Group은 client IP preservation을 끄고 동일 VM으로 돌아오는 경로를 검증한다.
7443는 NLB 전용 포트이며 서버의 별도 listener가 아니다.

웹 TG를 HTTP 80으로 전환하기 전 [HTTP offload 필수 확인](../docs/installation/NLB_CONFIGURATION.md#foreman-http-backend-적용-전-필수-확인)을 완료한다. 현재 configure는 프록시 헤더 설정을 자동 적용하지 않는다.

Rocky 9 x86_64 전환용 입력 초안은 [server-rocky9.json](examples/server-rocky9.json)이다. 필수 저장소·키·핀을 채우기 전에는 적용이 차단된다. RPM 저장소·DB 패키지·기존 실행기 전환 사항은 [설치 준비](../docs/installation/DEV_SERVER_INSTALL.md#rocky-9-x86_64-전환-입력)를 따른다.

## Rocky 9 x86_64와 반입 RPM 저장소

관리 서버 repo/install/config/ca-init과 preflight는 Rocky 9 x86_64를 허용한다. 제품 패키지의 실제 제공·통합 설치는 아직 검증 전이다.
Python은 추가하지 않는다. repo/install은 Bash+jq·curl(온라인 키 사용 시)·GPG·RPM·DNF를, config는 OpenVox에 포함된 Ruby를 사용한다.

```sh
cp bootstrap/examples/server-rocky9.json /root/foreman-server.json
# JSON을 편집: FQDN/인증서/정확한 package_versions/저장소/키 값을 입력한다.
bash bootstrap/server/foreman-repo.sh --config /root/foreman-server.json
bash bootstrap/server/openvox-repo.sh --config /root/foreman-server.json
bash bootstrap/server/openvox-install.sh --config /root/foreman-server.json
bash bootstrap/server/foreman-install.sh --config /root/foreman-server.json
```

위 명령은 plan만 출력한다. `unresolved`를 모두 해결한 후 검증한 단계에만 `--apply`를 붙인다.
OpenVox 설치 후 ca-init을 계획·실행하고 Foreman 설정 단계를 계획·실행한다. CA/PKI·최초 서명·정기 Agent 실행은 별도 검증한다.

Rocky 입력의 기본 `repositories.mode`는 `existing`이다.

| 입력 | 의미 |
| --- | --- |
| repositories.enabled_ids | 이미 등록된 승인 OS·반입 제품 repo ID 목록. 빈 목록·와일드카드 금지 |
| repository_key_files.foreman/openvox | 반입한 GPG 공개키 절대 경로 |
| repository_keys.foreman/openvox | 별도 확인한 공개키의 40자리 주 지문 |
| package_versions | 각 패키지의 정확한 VERSION-RELEASE. PostgreSQL은 16.x |

existing repo 단계는 키 지문 검증·RPM 키 등록만 하고 기존 repo 파일을 덮어쓰지 않는다.
install 단계는 `--disablerepo=*` 후 지정 ID만 활성화하고 각 repo의 gpgcheck를 강제한다.
사내 repo의 baseurl·gpgkey는 미리 올바르게 구성해야 한다. 다른 공급자의 키가 필요한 OS 의존성은
사내 승인 절차로 신뢰 키를 사전 배치한다. 서명 누락이나 키 불일치는 우회하지 않는다.
foreman-installer의 추가 의존성 설치에는 이 DNF 명령줄 허용 목록이 자동 승계되지 않으므로,
실제 폐쇄망 구성 시 installer가 볼 수 있는 활성 저장소도 승인 저장소로 제한하고 망 차단 테스트한다.

직접 repo 파일을 생성하려면 `repositories.mode=managed`를 사용한다. Foreman RPM은
`repositories.foreman.baseurl`과 `plugins_baseurl`에 검증한 공식/사내 HTTPS 또는 file:/// URL을 지정한다.
온라인 키는 `repositories.foreman.key_url`(HTTPS), 반입 키는 `repository_key_files.foreman`으로 지정한다.
둘 다 있으면 로컬 키를 우선한다. OpenVox managed mode는 기존 공식 EL9 URL을 사용하므로 폐쇄망에서는 existing 모드를 권장한다.

Rocky는 `config/packages/foreman-rpm.json`을 사용한다. PostgreSQL 16 AppStream 선택·module 충돌은
관리자가 사전 검토하며 스크립트가 module 전환이나 DB 재초기화를 자동 실행하지 않는다.
정확한 RPM 이름·지원 버전·x86_64 제공은 사내/공식 repoquery로 확인한 뒤 핀을 채운다.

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

- 관리 서버: Rocky 9 x86_64. Java 21 LTS를 선택하고 **사용자가 제시한 최소 기준 21.0.13 이상**을 확인한다.
  이는 모든 취약점이 해소됐다는 판정이 아니며 공급자 보안 권고·실제 빌드·OpenVox 호환성을 함께 확인한다.
- [Temurin 공식 다운로드](https://adoptium.net/temurin/releases/?version=21&os=linux&arch=x64&package=jdk)에서
  **Linux / x64 / JDK / tar.gz**를 선택한다. 맥북에서 받아도 macOS/ARM용을 선택하지 않는다.
- 실제 제공 버전·빌드 번호·파일명·출처·서명/해시를 기록한다. 현재 특정 tar.gz를 다운로드하거나 실서버에서 검증한 상태는 아니다.
- 서명·해시를 검증한 뒤 버전별 경로에 배치한다. 설치 디렉터리와 링크는 root가 관리하고 서비스 계정에 쓰기 권한을 주지 않는다.

```text
/opt/java/
├── jdk-21.0.13+실제빌드번호/  # 예시 이름. 실제 받은 버전/빌드로 변경
└── openvox-current -> 위 경로
```

Rocky의 `/etc/sysconfig/puppetserver`에 다음 설정을 사용한다. 기존 JVM 옵션 등 다른 설정은 보존한다.

```sh
JAVA_BIN=/opt/java/openvox-current/bin/java
```

[OpenVox Server 공식 사전 요구 사항](https://docs.openvoxproject.org/openvox-server/latest/install_pre.html)은
외부 JDK 사용 시 JAVA_BIN 지정을 안내한다. 배포판 JDK 외의 공급자 빌드는 실제 기동·Agent 통신 검증 후 적용한다.
JAVA_HOME이나 shell PATH만 변경한 것으로 systemd 서비스가 새 Java를 사용한다고 가정하지 않는다.
현재 bootstrap은 이 Java 배치·JAVA_BIN 설정을 자동 적용하지 않는다. installer 재실행 후에도 값이 유지되는지 확인한다.

**경로 지정은 RPM의 Java 의존성을 대신 충족하지 않는다.** 받은 OpenVox Server RPM의 Requires와 설치 트랜잭션을 확인한다.
필요한 OS Java RPM이 함께 설치될 수 있으며, 이를 --nodeps로 우회하거나 강제 삭제하지 않는다.
그 경우 서비스가 실제 사용하는 전용 JDK와 설치된 OS Java RPM을 모두 보안 업데이트 대상으로 기록한다.

### 교체와 다른 런타임의 관리

| 구성 요소 | 관리 방식 |
| --- | --- |
| Java | 전용 버전 경로 + JAVA_BIN. 보안 업데이트 확인·반입·교체는 직접 수행 |
| Foreman·플러그인·Smart Proxy | 공식 RPM과 installer로 호환 조합 관리 |
| Foreman용 Ruby·Rails | 호환되는 OS/Foreman RPM 조합. 임의 gem update·런타임 경로 변경 금지 |
| OpenVox Server·Agent와 Agent 내장 Ruby | 제품 패키지 단위 업데이트. 내장 Ruby만 교체하지 않음 |
| PostgreSQL·Apache·OpenSSL | OS/공식 저장소 패키지와 공급자 보안 수정으로 관리 |
| Puppet 코드·Hiera | Git 이력과 배포 버전으로 관리 |
| Node.js·npm·컴파일러 | 직접 소스 빌드할 때 준비. 공식 RPM 설치를 위해 별도 빌드 환경을 운영 서버에 만들지 않음 |

Java 교체는 새 버전 디렉터리에 준비 → 개발 검증 → 점검 시간에 링크 변경 → OpenVox Server 재시작 순서다.
실행 중인 JVM은 링크만 바꿔도 교체되지 않는다. `/opt/java/openvox-current/bin/java -version`으로 선택 경로를 확인하고,
재시작된 서비스의 실행 경로·로그·Catalog/Report 및 Agent 통신까지 확인한다. 실패 시 이전 링크로 되돌린 뒤 다시 재시작한다.
이전 디렉터리는 검증 완료 전 삭제하지 않는다. 제품/플러그인 업데이트의 DB 마이그레이션은 Java 링크 롤백으로 복구되지 않으므로
DB·설정·CA 상태 백업과 해당 제품의 복구 절차를 별도로 따른다.
