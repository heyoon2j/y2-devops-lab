# Foreman / OpenVox

Foreman에서 노드를 분류하고, OpenVox Agent가 서버 설정을 주기적으로 받아 적용하는 프로젝트다.

## 여기서 시작

1. [디렉터리 안내](docs/DIRECTORY_GUIDE.md) — 각 폴더와 파일이 하는 일
2. [설치 시작 안내](bootstrap/README.md) — 내가 수정할 입력과 실행 순서
3. [운영·관리 안내](docs/operations/README.md) — 설치 후 점검·변경·업데이트·백업

필요한 상세 내용은 [문서 안내](docs/README.md)에서 찾는다.

## 현재 준비 상태

- 관리 서버 목표: **Rocky Linux 9 x86_64**, 개발·운영 각각 NLB + Server1 + 로컬 DB로 시작
- 서버가 직접 받을 수 있는 패키지는 내부 저장소 사용, 나머지는 외부에서 받아 반입
- PostgreSQL만 내부 조회 가능하다고 확인했으며 **16.x 여부는 확인 필요**
- Rocky 설치 코드의 계획 테스트는 통과했지만, 실제 x86_64 패키지 제공·설치·통합은 미검증

맥북에서 번들을 준비하려면 [AI 전달용 요청서](docs/installation/MACOS_RPM_BUNDLE_AI_REQUEST.md)를 사용한다.

## 주요 폴더

```text
foreman-puppet/
├── bootstrap/       # Foreman·OpenVox·Agent 최초 설치와 등록
├── site-modules/    # Agent가 적용할 Role·Profile 코드
├── data/            # CSP·환경별 설정값
├── docs/            # 설명·구축·정책·운영 문서
├── scripts/         # 서버 정보 수집·설치 전 점검
└── tests/           # 코드·설치 계획 검증
```

설치 입력은 `bootstrap/config/server/server_active.json`을 직접 수정한다.
지속 관리할 설정값은 `data/`, 적용 기능은 `site-modules/`에서 관리한다.
파일별 역할은 [디렉터리 안내](docs/DIRECTORY_GUIDE.md)에 설명했다.

[분류표·예제·후속 TODO](docs/architecture/PROJECT_REFERENCE.md)는 필요할 때 참고한다.

관리 서버는 bootstrap/server/의 5단계, Agent는 bootstrap/agent/의 설치·설정 2단계를 사용한다. 외부 저장소 등록 템플릿은 없으며 받은 RPM/DEB로 설치한다. 구성 계획 YAML은 docs/architecture/dev-plan.yaml에 둔다.

## CA 운영 방향

현재는 관리 서버에 OpenVox CA를 공동 배치하고, Server2 도입 후에도 한 대만 활성화한다. 전용 CA 서버는 추후 분리한다.
EFS Regional 상태 공유는 검증 대상이며 아직 구현하지 않았다. 백업·복원 시험과 기존 CA 차단은 별도로 필요하다.
수동 전환 순서와 SSM 없는 SSH·AWS API 자동화 계획은 [장애 대응](docs/operations/FAILURE_RUNBOOK.md), 구축 순서는 [단계별 계획](docs/installation/PHASED_ROLLOUT.md)을 따른다.
