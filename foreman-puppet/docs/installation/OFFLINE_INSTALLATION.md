# 폐쇄망 설치 준비와 검증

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
`foreman.json`은 Ubuntu용이다. Rocky RPM 목록은 `bootstrap/config/packages/foreman-rpm.json`이며 실제 x86_64 제공·revision을 확인한다.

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

1. 해시·키 지문·RPM 서명을 재검증한다. 서명 검사를 끄거나 `--nogpgcheck`로 우회하지 않는다.
2. `file://` 로컬 repo 또는 폐쇄망 내부 HTTPS repo를 구성하고 승인된 GPG 키를 지정한다.
3. 접근 불가한 외부 repo를 비활성화하고 승인된 내부 repo와 반입 repo만으로 트랜잭션을 검토한다. 기존 서버 패키지/DB를 임의 교체하지 않는다.
4. 검증된 오프라인 설치 절차로 Foreman·OpenVox·DB를 설치하고 실제 버전·로그를 기록한다.
5. DNS·시간 동기화·CA 발급·Foreman/Smart Proxy 연동·테스트 Agent의 Catalog/Report·재적용 무변경을 확인한다.
6. NLB 443→80의 프록시 설정·로그인·PAT와 7443/8140 인증서 경로를 각각 확인한다.

OS RPM뿐 아니라 설치 중 가져오는 모듈/추가 아티팩트가 있는지도 외부망 차단 테스트에서 확인한다.
정기 보안 업데이트도 외부 검증 → 새 번들 반입 → 개발 검증 → 운영 적용 순서로 반복한다.

## 다음 작업

우선 플랫폼 보고서와 외부 다운로드용 Rocky x86_64 VM 준비 여부를 확인한다.
그다음 공식 패키지 지원 표와 정확한 다운로드 버전을 확정하고 기존 저장소 모드로 실제 설치를 검증한다.
실제 RPM 다운로드·서명 검증·설치 테스트는 아직 수행하지 않았다.
