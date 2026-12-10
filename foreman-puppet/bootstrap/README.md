# 설치 시작 안내

관리 서버 기준은 **Rocky Linux 9 x86_64**다. 이 페이지에서는 입력을 준비하고 실행 순서만 확인한다.
[전체 디렉터리 설명](../docs/DIRECTORY_GUIDE.md) · [설치 상세 참고](REFERENCE.md)

## 1. 패키지 준비

[폐쇄망 설치 절차](../docs/installation/OFFLINE_INSTALLATION.md)를 따른다.
현재 PostgreSQL만 내부 조회 가능하며 16.x 제공 여부는 확인 필요하다.
Foreman·installer·Proxy·플러그인·OpenVox는 외부 다운로드와 의존성 확인이 필요하다.
맥북 작업을 다른 AI에게 맡길 때는 [요청서](../docs/installation/MACOS_RPM_BUNDLE_AI_REQUEST.md)를 전달한다.

### 설치할 패키지

아래는 **Rocky 9 x86_64 관리 서버의 패키지·버전 기준**이다. 현재 계획을 기록한 표이며 최신 버전이나 실기 검증 완료를 뜻하지 않는다.

| RPM 패키지명 | 역할 | 버전 기준 | 준비 방법 |
| --- | --- | --- | --- |
| `foreman` | 웹·API·노드 관리 | 5.0.1 | 외부 다운로드·반입 |
| `foreman-installer` | 설치·설정 도구 | **5.0.1-1.el9** | 외부 다운로드·반입 |
| `foreman-proxy` | Smart Proxy | **5.0.1-1.el9** | 외부 다운로드·반입 |
| `rubygem-foreman_puppet` | Foreman Puppet 플러그인 | **미확정**. 10.1.3은 검토 후보 | 외부 다운로드·반입 |
| `openvox-server` | Catalog 생성·Agent 통신·내장 CA | 9.2.0 | 외부 다운로드·반입 |
| `openvox-agent` | 관리 서버 런타임·Agent | 9.4.0 | 외부 다운로드·반입 |
| `postgresql-server` | 로컬 DB | 16.x AppStream | 내부 저장소 조회 가능, 16.x 여부 확인 필요 |

이름의 `_`와 `-`를 그대로 사용한다. `foreman_puppet`은 플러그인 이름이며 위 표는 RPM 이름이다.
Ubuntu의 `ruby-foreman-puppet`·`postgresql-16`, PGDG의 `postgresql16-server`와 혼용하지 않는다.
installer·Proxy의 5.0.1-1.el9.noarch RPM은 [공식 목록](https://yum.theforeman.org/latest/el9/x86_64/)에서 확인한 값이다.
플러그인 10.1.3은 [소스 최소 요구 조건](https://github.com/theforeman/foreman_puppet/blob/v10.1.3/lib/foreman_puppet/register.rb)을 만족하는 후보일 뿐, Foreman 5.0용 RPM·전체 통합은 미확정이다.
Foreman·OpenVox의 정확한 RPM release와 DB patch는 실제 받은 파일/승인 저장소에서 확인해 입력의 핀을 채운다.
저장소의 최신 후보로 버전을 자동 변경하지 않는다. 제품 목록과 버전은 확인 후 입력 JSON에 관리자가 지정한다.

대상 노드에는 `openvox-agent` 본체와 필요한 의존성만 준비한다. `openvox-server`는 필요 없다. 관리 서버용 Foreman·Proxy·DB는 설치하지 않는다.
Ubuntu 20/22/24·Rocky 8/9·Amazon 2/2023의 x86_64/ARM64 **14개 조합과 버전 후보**는 [Agent 다운로드 표](../docs/installation/OS_COMPATIBILITY.md#대상-agent-다운로드-목록)를 따른다.

설치 실행기의 사전 도구는 `bash`, `jq`, `gnupg2`, `openssl`, `coreutils`, `util-linux`, `rpm`, `dnf`다.
온라인 키 다운로드를 사용할 때는 `curl`도 필요하다. 반입·사내 저장소로 먼저 준비하고, config에 쓰는 Ruby는 OpenVox 내장 런타임을 사용한다.
표는 직접 요청할 제품 패키지 목록이다. Apache·Java·관련 라이브러리 등 전체 의존성 RPM은
`dnf download --resolve --alldeps`로 함께 해결하며 실제 목록을 번들 manifest에 기록한다.
Java는 **OpenJDK 기반 Temurin 21 LTS, 사용자 최소 기준 21.0.13 이상**의 Linux x64 JDK tar.gz를 후보로 준비하고 전용 경로를 지정한다. 실제 제공 빌드·OpenVox 기동은 검증 전이다.
Apache·Ruby·사전 도구의 개별 버전은 아직 고정하지 않았으며 선택한 제품 RPM의 요구 조건과 실제 의존성 해석 결과를 기록한다.
[OpenJDK/Temurin 차이·다운로드·JAVA_BIN·교체 절차](REFERENCE.md#java와-런타임-관리)를 따른다. 전용 JDK를 지정해도 RPM의 Java 의존성은 별도로 충족해야 한다.
OpenVox Server와 함께 쓰는 Agent는 관리 서버에도 설치한다. Python을 별도로 설치하는 구성은 아니다.


## 2. 입력 작성

프로젝트 루트 `foreman-puppet/`에서 실행한다.

```sh
cp bootstrap/examples/server-rocky9.json ./server-input.json
```

`server-input.json`을 편집하고 Git에 커밋하지 않는다. 입력을 만든 뒤 명령을 실행한다.

| 수정할 입력 | 값 |
| --- | --- |
| FQDN 항목 | 실제 서버·Foreman·Puppet·CA DNS 이름 |
| repositories.enabled_ids | 미리 등록한 승인 OS·반입 저장소 ID |
| repository_key_files | 반입한 GPG 공개키의 절대 경로 |
| repository_keys | 별도 확인한 GPG 키의 주 지문 |
| package_versions | 실제 저장소의 정확한 패키지 버전 |
| tls | 준비한 내부 서비스 인증서·키의 경로 |

`repositories.mode=existing`을 유지하면 기존 저장소를 사용한다. null·빈 목록은 필요한 단계의 적용을 막는다.
[Rocky 패키지 목록](config/packages/foreman-rpm.json)과 [OpenVox 목록](config/packages/openvox-server.json)을 확인한다.

## 3. 계획 확인 후 단계별 적용

```sh
bash bootstrap/server/foreman-repo.sh --config ./server-input.json
```

기본은 **plan**이며 설치하지 않는다. `unresolved`가 비어 있는지 보고 계획한 동작을 검토한다.
실제 적용할 때만 같은 명령에 `--apply`를 붙이고 대상 서버에서 root로 실행한다.

| 순서 | 실행 파일 | 하는 일 |
| --- | --- | --- |
| 1 | server/foreman-repo.sh, server/openvox-repo.sh | 로컬 키 검증·등록. existing 모드는 repo 파일 보존 |
| 2 | server/openvox-install.sh | OpenVox Server·Agent 설치 |
| 3 | server/foreman-install.sh | Foreman·Proxy·플러그인·DB 설치 |
| 4 | server/ca-init.sh | 새 서버의 내장 CA 초기화. 기존 CA는 보존 |
| 5 | server/configure.sh | Foreman·OpenVox·Proxy 설정 |

표의 경로 앞에는 `bootstrap/`을 붙인다. 각 단계마다 먼저 plan을 확인한다.
Foreman/OpenVox 설정 단계는 같은 전체 구성의 진입점이므로 둘을 반복 실행할 필요가 없다.

## 적용 전에 남은 확인

실제 EL9 x86_64 패키지 제공·의존성·PostgreSQL 16 stream·PKI를 검증한다.
installer가 추가 설치에 사용할 활성 저장소도 승인 저장소로 제한한다.
웹 HTTP 80의 프록시 설정·CA 서명·첫 Agent 적용은 별도로 검증한다.
세부 조건·키 권한·저장소 설정은 [설치 상세 참고](REFERENCE.md)에 있다.
