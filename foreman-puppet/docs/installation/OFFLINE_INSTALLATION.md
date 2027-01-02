# 폐쇄망 다운로드·검증 상세

관리 서버의 최종 반입 위치는 `foreman-puppet/bootstrap/packages/`이다. 번들 출력의 RPM·repodata는 `packages/rpm/`, GPG 공개키는 `bootstrap/config/keys/`, 검증 기록은 `packages/manifests/`로 배치한다. 다른 OS/CPU용 Agent 번들은 분리한다. 입력 작성과 `server/repo.sh` 실행 순서는 [설치 시작 안내](../../bootstrap/README.md)를 따른다.

관리 서버 목표는 Rocky Linux 9 x86_64이며 외부 저장소 접근이 제한된다.
서버에서 접근 가능한 사내/승인 저장소는 직접 사용하고, 접근 불가한 패키지·의존성만 외부에서 준비해 반입한다.
내부 저장소와 반입 로컬 저장소를 함께 사용해 의존성을 검증한다. 아래 전체 번들 절차는 외부 반입이 필요한 부분에 적용한다.
**폐쇄망에서 쓸 수 있다는 것과 해당 OS/CPU에 제품이 지원된다는 것은 별개다.**
제품별 RPM 이름·준비 방법은 [설치 패키지 표](../../bootstrap/README.md#설치할-패키지)를 기준으로 한다.
현재 저장소에는 완성된 오프라인 설치 번들이 없다. Foreman/OpenVox의 Rocky 9 x86_64 지원과 RPM 제공부터 확인해야 한다.
bootstrap은 Rocky 9 x86_64와 existing 저장소 모드를 지원한다. 로컬 키와 승인된 repo ID를 지정하고 plan을 검토한 뒤 실행한다.

대상 노드용 본체·CPU·버전·폴더 목록은 [Agent 14개 조합](OS_COMPATIBILITY.md#대상-agent-다운로드-목록)을 따른다. 관리 서버용 RPM 번들과 분리한다.

## 1. 내부 서버 현황 수집

[플랫폼 수집 스크립트](../../scripts/collect-offline-platform.sh)를 내부 서버로 복사하고 일반 사용자로 실행한다.

```sh
bash collect-offline-platform.sh > platform-report.txt
```

OS 세부 버전·CPU·설치 RPM·로컬 module 상태를 출력한다. 패키지 설치나 인터넷 연결·dnf 갱신은 하지 않는다.
RPM 목록에는 내부 패키지명이 포함될 수 있으므로 보고서는 사내 반출 기준에 맞춰 취급한다.
저장소 URL/계정·토큰·인증서 개인키는 수집하지 않는다. 이 보고서는 호환성 검증 완료를 의미하지 않는다.

## 2. 다운로드 전에 지원 조합 결정

다음 항목의 공식 지원 OS/CPU·정확한 버전·RPM 제공 여부를 표로 기록한다.

| 구성 요소 | 확인할 사항 |
| --- | --- |
| Foreman·installer·Smart Proxy | EL9 x86_64 저장소 제공, 해당 Foreman 버전의 지원 OS |
| foreman_puppet 플러그인 | Foreman 버전과 Ruby/RPM 의존성 |
| OpenVox Server·Agent | EL9 x86_64 패키지, Server·Agent 버전 호환성 |
| PostgreSQL | Foreman 지원 버전, EL9 x86_64 저장소·module 충돌 |
| httpd·Java·Ruby 및 기타 의존성 | 선택한 패키지가 요구하는 전체 의존성·module stream |

확인되지 않은 패키지에 다른 EL 메이저 버전 RPM이나 aarch64 RPM을 대체 사용하지 않는다. 패키지가 없으면 다운로드로 해결되지 않는다.
이 경우 관리 서버 OS/CPU 또는 제품 버전 변경을 결정하고 나서 설치 코드를 수정한다.
관리 서버 패키지 목록은 `bootstrap/config/server/package-lists/foreman.json`이며 Rocky 9 x86_64용이다. 실제 제공·revision을 확인한다.

### PostgreSQL 반입 선택

이번 로컬 DB는 **Rocky 9 AppStream의 PostgreSQL 16**으로 선택한다. 패키지명은 `postgresql-server`이며 PGDG의 `postgresql16-server`와 혼용하지 않는다.
사용자가 확인한 공식 패키지는 [postgresql-server-16.16-1.module+el9.9.0+40523+330be0f8.x86_64.rpm](https://download.rockylinux.org/pub/rocky/9/AppStream/x86_64/os/Packages/p/postgresql-server-16.16-1.module%2Bel9.9.0%2B40523%2B330be0f8.x86_64.rpm)이다. 공통 bootstrap/config/version.json에 `16.16-1.module+el9.9.0+40523+330be0f8`을 고정했다. 이 링크 확인은 서명·의존성·실제 설치 검증을 뜻하지 않는다. **el9.9.0 모듈 빌드**이므로 대상 Rocky의 실제 세부 버전과 승인 AppStream/module metadata의 호환성을 먼저 확인한다.

내부 서버와 같은 Rocky 9 세부 버전·x86_64의 **별도 다운로드 VM/컨테이너**에서, 승인된 Rocky BaseOS/AppStream만 활성화하고 아래 순서로 후보를 확인한다. dnf-plugins-core가 준비돼 있어야 한다.

```sh
sudo dnf module enable postgresql:16
dnf repoquery --latest-limit=1 --qf '%{name} %{version}-%{release} %{arch}' postgresql-server
dnf download --resolve --alldeps --destdir ./postgresql16-rpms 'postgresql-server-16.16-1.module+el9.9.0+40523+330be0f8.x86_64'
```

module enable은 다운로드 환경의 설정을 변경한다. 기존 DB가 있는 관리 서버에서 무작정 실행하는 절차가 아니다.
조회·다운로드 시점이 달라지면 받은 RPM을 최종 기준으로 대조한다. 해당 폴더에서 다음으로 실제 VERSION-RELEASE를 확인하고 공통 config/version.json의 고정값과 대조한다. 서버 RPM 한 개만으로는 충분하지 않으며 postgresql 본체·라이브러리 등 필요한 의존성을 다운로드 환경의 DNF로 함께 해결한다.

```sh
rpm -qp --qf '%{NAME} %{VERSION}-%{RELEASE} %{ARCH}\n' ./postgresql16-rpms/postgresql-server-*.rpm
```

본체와 의존성뿐 아니라 **원본 module metadata**도 보존한다. 위 다운로드 명령만으로 완성된 모듈 저장소가 만들어지지는 않는다. 다음 절의 저장소 metadata·서명·해시·폐쇄망 설치 검증까지 진행한다.

## 3. 외부 다운로드 환경에서 번들 생성

맥북에서 다른 AI에게 준비를 맡길 때는 [컨테이너 번들 작업 요청서](MACOS_RPM_BUNDLE_AI_REQUEST.md)를 전달한다.

지원 확인 후 **내부와 같은 Rocky 세부 버전·x86_64·module stream**의 외부 VM을 준비한다.
Apple Silicon 맥북에서 받더라도 다운로드 컨테이너는 linux/amd64로 실행한다. ARM64 다운로드 환경과 혼용하지 않는다.

1. 승인된 공식 저장소와 GPG 공개키를 준비하고 별도 공식 경로로 키 지문을 확인한다.
2. 정확한 `name-epoch:version-release.arch` 설치 목록을 고정한다. OS 의존성과 도구도 포함한다.
3. 외부 VM에서 dnf-plugins-core의 `dnf download --resolve --alldeps --destdir ...`로 전체 의존성을 받는다.
   `--alldeps`를 생략하면 다운로드 VM에 이미 설치된 의존성이 누락될 수 있다.
   이 명령의 실제 패키지 인자는 2단계 검증 후 확정하며, 현재 실행 가능한 제품별 다운로드 명령은 제공하지 않는다.
4. `createrepo_c`로 로컬 저장소 메타데이터를 생성한다. module stream이 필요한 패키지는 원본 modulemd/저장소
   메타데이터를 보존한 미러 등으로 처리한다. 단순 RPM 모음+createrepo만으로 모듈 저장소가 완성됐다고 보지 않는다.
5. 신뢰한 키로 `rpmkeys --checksig`를 검사한다. 키가 없어서 검증되지 않는 상태를 성공으로 취급하지 않는다.
6. 번들의 모든 파일에 SHA-256 목록을 만들고, 사내 반입 승인 절차로 목록의 신뢰성을 확보한다.
   해시는 전송 손상 확인이며 그 자체로 출처를 보증하지 않는다.
7. 외부 접근을 차단한 동일 OS/CPU 테스트 VM에서 **번들 저장소만 활성화**해 의존성 해석·설치·서비스 기동을 검증한다.
   깨끗한 VM 검증과 실제 서버 RPM/module 목록과의 충돌 검증을 함께 수행한다.

번들은 다음처럼 관리한다. 서버용과 대상 Agent용 번들은 OS·CPU·버전별로 분리한다.

```text
bundle-rocky9-x86_64/
├── repo/                  # RPM·repodata·필요한 module metadata
├── keys/                  # 검증된 공급자 GPG 공개키
├── manifests/             # 고정 NEVRA·저장소/키 출처·module stream
├── SHA256SUMS              # 반입 파일 무결성 목록
└── validation-report.txt  # 외부망 차단 상태의 설치·통합 검증 결과
```

실행 파일·인증서 개인키·PAT를 이 저장소나 공통 번들에 포함하지 않는다.

## 4. 반입 후 검증·설치

외부 준비가 끝나면 [설치 시작 안내](../../bootstrap/README.md#2-서버에-올릴-파일)의
반입 경로 → 해시/서명 → local repo → 입력 → Java → CA/설정 순서로 진행한다.
이 문서는 다운로드 환경의 의존성·module metadata·출처 검증 상세를 담당하며 설치 명령은 중복 관리하지 않는다.
정기 보안 패치도 검증 번들을 새로 준비하고 [운영 업데이트 절차](../operations/README.md#버전-업데이트)를 따른다.

## 다음 작업

우선 플랫폼 보고서와 외부 다운로드용 Rocky x86_64 VM 준비 여부를 확인한다.
그다음 공식 패키지 지원 표와 정확한 다운로드 버전을 확정하고 기존 저장소 모드로 실제 설치를 검증한다.
실제 RPM 다운로드·서명 검증·설치 테스트는 아직 수행하지 않았다.

## PostgreSQL 16.16 다운로드 기준과 미확인 항목

2027-01-02 확인 기준, 공식 PostgreSQL Git 저장소의 최신 정식 16.x 태그는 REL_16_16이며 릴리스 노트에 2026-11-12 공개일과 보안 수정 사항이 기록돼 있다. 로컬 다운로드 목표를 16.16으로 정한다.
사용자가 공식 Rocky AppStream의 해당 RPM 링크를 확인했다. 이는 모든 CVE가 없거나 설치가 검증됐다는 보장은 아니다. 서명된 공급자 패키지·의존성·errata·전체 VERSION-RELEASE를 별도 확인해야 한다. AppStream16.16이 없으면 임의의 EL/PGDG 패키지로 대체하지 말고 지원되는 공급원/설치 경로를 다시 결정한다.
별도 Rocky9 x86_64 다운로드 환경에서 postgresql:16 stream을 선택한 뒤 repoquery 결과에 실제 16.16이 있는지 확인하고 위 버전 지정 명령을 실행한다. 본체와 의존성·module metadata·서명/해시 검증까지 완료한다.
Aurora는 별도 릴리스 일정이다. 서울16.16/db.serverless 생성 가능 여부는 미확인이며 로컬 RPM 선택만으로 Aurora 목표가 확정되지는 않는다.
근거: [공식 16.16 릴리스 소스](https://github.com/postgres/postgres/blob/REL_16_16/doc/src/sgml/release-16.sgml).
