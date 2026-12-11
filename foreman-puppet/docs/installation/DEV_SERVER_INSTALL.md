# 1단계 개발 서버 설치 준비

이 문서는 **설치 전 확인할 조건**만 다룬다. 버전·올릴 파일·저장소·입력·실행 명령은
[설치 시작 안내](../../bootstrap/README.md)를 따른다. 설치 후 작업은 [운영·관리 안내](../operations/README.md)로 이동한다.

## 설치 기준표

| 항목 | 기준·남은 확인 |
| --- | --- |
| 플랫폼 | Rocky 9 x86_64. 실제 기존 서버 교체/OS 설치와 구분 |
| 배치 | 개발·운영 각각 NLB + Server1 + 로컬 DB → RDS → Server2 추가 |
| 자원 | 후보 8 vCPU·32 GiB·100 GiB SSD. 실제 대상 규모 부하 검증 필요 |
| 버전 | [설치 버전 표](../../bootstrap/README.md#설치할-패키지)가 기준. 다른 문서에 별도 버전을 고정하지 않음 |
| 네트워크 | AWS 위치·VPC·DNS·CSP 간 연결·SG와 [NLB 설정](NLB_CONFIGURATION.md) 확인 |
| 인증 | NLB ACM, 내부 서비스 PKI, Agent 내장 CA를 분리 |
| 대상 Agent | [14개 OS·CPU 표](OS_COMPATIBILITY.md#대상-agent-다운로드-목록). Ubuntu20은 지원·설치 입력 미확정 |
| 검증 상태 | 계획/Catalog 테스트와 실제 RPM 의존성·서버 설치·연동 검증은 별개 |

## 입력 파일과 사전 점검

[dev.example.yaml](../../server/dev.example.yaml)은 계획값이며 installer가 읽는 JSON이 아니다.
실제 입력은 [server-rocky9.json](../../bootstrap/examples/server-rocky9.json)을 복사해 작성한다.

[server-preflight.sh](../../scripts/server-preflight.sh)는 읽기 전용 OS·사양·DNS·포트 점검이다.
host/CA는 초기 Server1로, Foreman/Puppet/내부 서비스 별칭은 NLB로 연결한다. 실제 이름 5개를 전달한다.

```sh
bash scripts/server-preflight.sh --help
```

기존 서비스·DB·CA가 있으면 새 설치로 덮지 않는다. 스크립트는 NLB 실체·SG·라우팅·TLS·PKI·패키지 가용성을 검증하지 않는다.
시간 동기화·순방향/PTR DNS·대상 노드 경로·서명 키·내부 인증서·백업 목적지도 준비한다.

## 다음 설치 절차에서 구현할 내용

현재 최초 설치는 [시작 안내](../../bootstrap/README.md)의 실행 단계를 사용한다.
남은 검증은 반입 의존성·PostgreSQL16 stream·Java21 RPM 실제 버전, HTTP80 프록시 설정, Foreman/Proxy/ENC,
CA 발급·서명과 테스트 Agent 실제 적용이다. RDS/Server2 적용 자동화·통합 readiness는 후속이다.

## Rocky 9 x86_64 전환 입력

기존 Ubuntu 예제와 Rocky RPM 목록을 혼용하지 않는다. Rocky는 foreman-rpm.json, AppStream postgresql-server 16.x 기준이다.
module reset/enable이나 기존 DB 초기화를 자동 수행하지 않는다. 입력과 local repo 구성은 시작 안내에서 확인한다.
