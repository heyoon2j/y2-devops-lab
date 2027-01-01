# AI 작업 요청: 맥북에서 Rocky 9 x86_64용 RPM 번들 만들기

관리 서버의 최종 반입 위치는 `foreman-puppet/bootstrap/packages/`이다. 번들 출력의 RPM·repodata는 `packages/rpm/`, GPG 공개키는 `packages/keys/`, 검증 기록은 `packages/manifests/`로 배치한다. 다른 OS/CPU용 Agent 번들은 분리한다. 입력 작성과 `server/repo.sh` 실행 순서는 [설치 시작 안내](../../bootstrap/README.md)를 따른다.

아래 요청을 AI에게 전달하고 이 문서 또는 내용을 함께 제공하세요.
이 문서는 작업 요청서이며, 실행 완료한 다운로드 스크립트나 검증 보고서가 아닙니다.

---

## 목표와 환경

맥북에서 Docker 컨테이너를 이용해 **Rocky Linux 9 x86_64 관리 서버용 RPM 번들**을 만들어 주세요.
내부 서버는 외부 저장소 접근이 제한되어 있어, 외부에서 다운로드한 파일을 반입해야 합니다.

- 맥북의 Apple Silicon/Intel 여부와 Docker 사용 가능 여부부터 확인하세요. Docker가 없으면 설치 방법을 안내하세요.
- **관리 서버용** 다운로드 컨테이너는 명시적으로 `linux/amd64`를 사용하세요. Agent용은 각 대상 CPU에 맞춰 linux/amd64 또는 linux/arm64를 선택하세요. Apple Silicon Mac이면 x86_64 에뮬레이션 필요 여부와 동작을 확인하세요.
- 공식 Rocky Linux 9 이미지를 사용하고 이미지 태그·digest와 컨테이너의 OS 버전·CPU를 기록하세요.
- 실제 서버의 Rocky 9 세부 버전·설치 RPM·module 상태 보고서가 있으면 그것을 기준으로 맞추세요.
  보고서가 없으면 그 한계를 기록하고 실제 서버에서 검증됐다고 표현하지 마세요.
- 호스트에는 Linux 패키지를 설치하지 말고 컨테이너 안에서 DNF·RPM·GPG·createrepo_c를 실행하세요.
- 결과물은 맥북의 지정한 작업 폴더에 bind mount로 보존하세요. 컨테이너 삭제 후에도 남아야 합니다.
- privileged 모드·Docker socket mount·맥북 전체 디렉터리 mount는 필요 없습니다.

## 준비할 패키지

| 패키지 | 용도 | 선택 버전 후보 |
| --- | --- | --- |
| foreman | Foreman 웹·API | 5.0.1 |
| foreman-installer | 설치·설정 | 5.0.1-1.el9 |
| foreman-proxy | Smart Proxy | 5.0.1-1.el9 |
| rubygem-foreman_puppet | Foreman Puppet 플러그인 | 11.2.1 — Foreman 5.0 패키징 기준, 전체 RPM release·서명 확인 필요 |
| openvox-server | OpenVox Server·내장 CA | 9.2.0 |
| openvox-agent | 서버 의존 런타임 | 9.4.0 |

서버 버전 기준과 미확정 항목은 [설치 패키지·버전 표](../../bootstrap/README.md#설치할-패키지)를 함께 확인하세요. installer·Proxy의 전체 RPM 버전은 확인한 후보이며 최종 번들 의존성·서명 검증을 수행하세요.

PostgreSQL은 내부 저장소에서 조회 가능하므로 별도 최상위 다운로드 대상으로 지정하지 않습니다.
다만 내부 PostgreSQL **16.x** 제공 여부는 아직 확인해야 합니다. 제품 의존성 해석 과정에서 PostgreSQL 관련
RPM이 내려오는 것은 허용하고, 실제 설치할 내부 패키지와 버전이 충돌하지 않는지 별도 확인하세요.
관리 서버 번들과 별도로 **대상 Agent 번들도 준비**하세요. [Agent 다운로드 목록](OS_COMPATIBILITY.md#대상-agent-다운로드-목록) 문서를 함께 전달받아 Ubuntu 20/22/24·Rocky 8/9·Amazon 2/2023 각각 두 CPU, 최대 14개 조합을 기준으로 하세요.
Ubuntu 20은 지원·제공 확인 전 버전을 확정하지 마세요. 나머지는 Agent 9.4.0 후보, AL2만 8.33.0 후보입니다.
각 OS/CPU별 환경에서 해석하고, Ubuntu는 RPM/createrepo 대신 APT/DEB 저장소 서명·해시 방식으로 준비하세요.
아래 RPM 절차는 관리 서버 및 RPM 계열 Agent에 적용하며, DEB 의존성 수집은 별도 실행기로 작성하세요.

## Java RPM 포함

2026-12-11 결정에 따라 Java도 RPM으로 준비하세요. 이전 tar.gz·별도 java/ 폴더 지시는 대체합니다.
Rocky9 x86_64의 java-21-openjdk-headless 21 LTS, 사용자 최소 기준21.0.13 이상과 필요한 의존성을
제품 RPM과 같은 repo/에 넣고 실제 공급자·전체 VERSION-RELEASE·서명을 기록하세요.
원하는 버전이 없으면 임의의 낮은 버전을 받지 말고 결과를 보고하세요. 받은 OpenVox RPM의 추가 JDK 요구도 확인하세요.
설치 후 rpm -ql로 확인한 Java 경로를 JAVA_BIN에 지정하는 가이드를 제공하고 실제 기동은 별도 검증으로 남기세요.
Java는 OpenVox Server용이며 Agent 번들에는 포함하지 마세요. 최소 버전 충족만으로 전체 취약점 해소라고 표시하지 마세요.
[런타임 관리 기준](../../bootstrap/REFERENCE.md#java와-런타임-관리)을 따르세요.

## 가장 먼저 할 검증

**위 버전이 EL9 x86_64로 실제 제공되는지는 아직 미확인입니다.**

1. 공식 Foreman·플러그인·OpenVox 문서와 RPM 저장소에서 OS/CPU 지원, 버전 호환성을 확인하세요.
2. 공식 URL·키 다운로드 URL·GPG 주 지문을 근거 링크와 확인일로 기록하세요. URL이나 지문을 추측하지 마세요.
3. repoquery 등으로 실제 패키지 이름·정확한 NEVRA·아키텍처·공급 저장소를 확인하세요.
4. 선택 버전이 없거나 OS/CPU 지원이 안 되면 해당 이유와 가능한 대안을 보고하세요.
   aarch64/EL8/다른 EL 메이저 RPM으로 대체하거나 제품 버전을 임의 변경하지 마세요.
   프록시/네트워크 차단과 실제 패키지 미제공도 구분하세요.

## 만들어 줄 실행 파일과 절차

복사해서 실행할 수 있도록 다음을 작성하고, 가능한 단계는 실제 실행하여 검증하세요.

1. **Dockerfile 또는 동등한 컨테이너 실행 방법**: 공식 Rocky 9 x86_64 환경과 다운로드·저장소 생성 도구 준비.
2. **download.sh**: 공식 저장소·검증된 GPG 키 설정 → 버전 고정 → `dnf download --resolve --alldeps` 실행.
   DNF가 컨테이너에 이미 설치된 의존성도 빠뜨리지 않도록 하세요. 관리 서버 산출물은 x86_64/noarch만 허용하세요. ARM64 Agent는 aarch64/noarch(RPM), arm64/all(DEB) 등 해당 대상 패키지 아키텍처를 검증하세요.
3. **검증·메타데이터 생성**: 신뢰한 키로 모든 RPM의 서명을 확인한 뒤 createrepo_c 실행.
   NOKEY·서명 실패를 성공 처리하거나 --nogpgcheck로 우회하지 마세요.
   module 패키지가 있으면 원본 module metadata 보존 등으로 처리하세요. createrepo만으로 충분하다고 가정하지 마세요.
4. **무결성·목록**: 정확한 NEVRA, repo ID·출처, GPG 키 지문, module stream, 이미지 digest와 도구 버전을 기록하세요.
   SHA256SUMS는 최종 파일을 다 만든 뒤 생성하고 자기 자신은 제외하세요.
   해시만으로 출처가 검증되는 것은 아니므로 키 지문·공식 출처 검증을 별도로 유지하세요.
5. **오프라인 의존성 검증**: 별도의 새 컨테이너에서 외부 네트워크를 끄고 번들 로컬 repo만으로
   트랜잭션을 해석해 누락을 확인하세요. 기존 컨테이너의 패키지 캐시 때문에 성공하지 않도록 하세요.
   내부 repo와 함께 설치할 경우 필요한 전제/추가 의존성을 명시하세요.
6. **반입 가이드**: 내부에서 해시·RPM 서명 재검증, file:// 로컬 repo 생성, 실제 repo ID 확인,
   기존 사내 repo와 함께 트랜잭션 검토하는 절차를 작성하세요.

다운로드 작업으로 Foreman 서비스를 실행하거나 CA를 생성하지 마세요.
컨테이너에서 의존성 검사가 성공해도 systemd·SELinux·서비스·DB·Foreman/OpenVox 연동 검증이 끝난 것은 아닙니다.
그 검증은 실제 Rocky 9 x86_64 테스트 VM에서 별도로 해야 합니다.

## 결과물

```text
작업폴더/
├── Dockerfile
├── download.sh
├── README.md                       # 맥북 실행·재실행·반입 방법
└── bundle-rocky9-x86_64/
    ├── repo/                       # RPM·repodata·필요한 module metadata
    ├── keys/                       # GPG 공개키만, 개인키 금지
    ├── manifests/                  # 버전·출처·지문·이미지·module 목록
    ├── validation-report.txt       # 실행 결과와 미검증 항목 구분
    └── SHA256SUMS
```

최종 답변에는 맥북에서 실행할 명령, 결과 폴더, 다운로드한 정확한 버전과 CPU,
검증 성공/실패 및 남은 실제 서버 검증을 간결하게 정리하세요.
토큰·비밀번호·인증서 개인키를 코드·이미지·번들·로그에 넣지 마세요.

Agent 결과물은 관리 서버 번들과 분리한 `agent-bundles/<OS-버전-CPU>/`에 저장하고, 각 조합의 다운로드/서명/의존성 검사와 미검증 항목을 기록하세요. 한 OS/CPU의 성공을 전체 조합 성공으로 표시하지 마세요.
