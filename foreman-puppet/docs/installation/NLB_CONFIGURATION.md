# NLB · Target Group 설정

개발·운영에 각각 internal NLB를 생성한다. 아래는 AWS 콘솔/구현에 사용할 계획이며 AWS 리소스 생성 코드는 아니다.
현재 값은 [계획 YAML](../architecture/dev-plan.yaml)에 기록한다. 1단계에는 모든 TG에 Server1만 등록하고,
RDS 전환 후 3단계에 일반 서비스 TG에 Server2를 추가한다. CA TG에는 활성 CA 한 대만 둔다. CA는 단일 활성 서버를 유지한다.

## Listener와 Target Group

| Listener | Target Group 이름 예시 | TG 프로토콜·포트 | TLS 인증서 | 초기 Health check |
| --- | --- | --- | --- | --- |
| TLS 443 | foreman-web | TCP 80 | NLB에 ACM, backend HTTP | TCP traffic-port (80) |
| TCP 7443 | foreman-service | TCP 443 | NLB 없음, 서버의 내부 서비스 인증서 | TCP traffic-port (443) |
| TCP 8140 | openvox-agent | TCP 8140 | NLB 없음, Agent·서버의 OpenVox CA 인증서 | TCP traffic-port (8140) |
| TCP 28140 | openvox-ca | TCP 8140 | NLB 없음, 내장 CA mTLS 통과 | TCP traffic-port (8140) |

네 TG의 target type은 instance, 대상 포트는 표와 같다. Listener의 기본 동작은 해당 TG로 forward한다.
TCP Listener도 실제 애플리케이션 통신은 TLS/mTLS다. NLB는 이 TLS를 종료하지 않는다.
웹 TLS Listener에는 ACM ARN과 조직이 승인한 TLS 1.2 이상 보안 정책을 지정한다.
NLB 443은 승인된 웹/API 클라이언트에 개방한다는 의미이며 인터넷 공개 NLB를 의미하지 않는다.

- IP 유형: 우선 IPv4. 향후 IPv6 지원 시 SG·DNS·접근 경로를 함께 변경한다.
- SG는 NLB 생성 시 연결한다. SG 없이 만든 NLB에는 나중에 SG를 추가할 수 없다.
- TG의 `preserve_client_ip.enabled=false`, `proxy_protocol_v2.enabled=false`를 명시한다.
  특히 관리 서버가 서비스 NLB를 호출한 뒤 자기 자신으로 돌아오는 hairpin 경로를 검증한다.
  backend 로그에는 원래 클라이언트 IP가 보존되지 않으므로 이를 감사 설계에 반영한다.
- 복수 AZ의 서브넷을 선택한다. 현재 계획은 cross-zone을 활성화해 단일 대상 및 AZ별 대상 불균형을 처리한다.
  Server2 추가 시 AZ별 배치·잔여 용량·교차 AZ 비용을 검토한다.
- Health interval 30초, healthy/unhealthy threshold 각 3회로 시작한다. 실제 제외 시점은 단순히 90초로 보장되지 않는다.
- 실제 앱/DB·Compiler 준비 상태는 TCP 검사만으로 알 수 없다. 운영 HA 전 readiness 검증이 필요하며,
  모든 대상 unhealthy 시 NLB fail-open 가능성도 반영한다.

## 보안 그룹

| 위치 | inbound 허용 |
| --- | --- |
| NLB SG | 443: 승인된 사용자·user-data 실행 노드, 7443: 관리 서버, 8140: 관리 대상 노드 네트워크, 28140: 노드·관리 서버 |
| EC2 SG | NLB SG를 소스로 80·443·8140 허용 |
| 각 Smart Proxy EC2 SG | Foreman 관리 서버에서 해당 서버 8443 허용 |
| 활성 CA EC2 SG | CA TG도 NLB SG에서 내부 8140으로 연결. 서버의 28140 inbound는 불필요 |

NLB SG outbound도 TG/health 대상 80·443·8140을 허용한다. EC2 SG는 NLB SG를 참조해 직접 우회 접근을 제한한다.
정상 CA 경로는 NLB:28140이며 클라이언트의 직접 8140 우회 허용은 기본 경로로 두지 않는다. 로컬 DB 5432는 NLB로 노출하지 않는다.
각 SG 참조 가능 여부와 AWS/GCP/KC 간 라우팅·CIDR·방화벽은 실제 네트워크에서 확인한다.
22는 Puppet 적용용으로 필요하지 않으며 SSH 관리가 필요한 경우 별도 승인 경로로 제한한다.

## Foreman HTTP backend 적용 전 필수 확인

웹 경로는 `HTTPS → NLB → HTTP:80`으로 바뀐다. HTTPS 443 vhost는 내부 7443 연동에 계속 필요하므로
`foreman.ssl=false`로 끄지 않는다. installer 템플릿은 HTTP 80과 HTTPS 443을 유지한다.
외부 URL은 계속 `https://foreman_fqdn`, 내부 서비스 URL은 `https://foreman_service_fqdn:7443`이다.

**현재 설치 코드는 HTTP offload의 프록시 헤더 구성을 자동 적용하지 않는다.** 실제 Foreman/installer 버전에서
다음 설정을 검증·지속 관리하기 전 웹 TG를 80으로 전환하지 않는다. NLB 설정만 바꾸면 리다이렉트 루프가 날 수 있다.

1. NLB는 L4라 `X-Forwarded-Proto`를 추가하지 않는다. NLB 전용 HTTP vhost가 애플리케이션으로 전달할 때
   `X-Forwarded-Proto: https`를 강제로 설정해야 한다. 클라이언트가 준 값을 그대로 신뢰하지 않는다.
2. HTTP vhost에서 클라이언트가 보낸 `SSL-CLIENT-*` 및 외부 인증 신원 헤더를 제거/초기화한다.
   PAT·세션 인증은 Foreman이 검증하며 HTTP 요청을 인증서 인증으로 취급하지 않는다.
3. 기본 vhost에는 HTTP의 proto 헤더 설정이 있으므로 별도 파일에 헤더 한 줄을 추가하는 것만으로 충분하다고 가정하지 않는다.
   설치된 puppet-foreman의 `foreman::config::apache::http_vhost_options` 등 지원되는 설정 경로와 병합 동작을 확인한다.
   Foreman installer 재실행 후에도 유지돼야 한다.
4. NLB를 통해 로그인·리다이렉트·Secure cookie·PAT 등록 API를 확인한다. 내부 7443의 클라이언트 인증서 인증도 회귀 확인한다.
   NLB를 우회한 HTTP 80 접속은 SG에서 차단됐는지 확인한다.

backend HTTP 구간은 평문이다. 해당 구간까지 암호화가 필요해지면 웹 TG를 TLS 443으로 되돌리는 별도 결정이 필요하다.

## CA 전용 타겟그룹과 직접 Proxy 경로

공통 서비스 DNS는 `foreman.zootopia.test.internal`이며 웹443·내부7443·Agent8140·CA28140에 같은 DNS를 사용한다.
28140은 프로젝트에서 선택한 NLB CA 접속 포트이며 OpenVox 기본 포트나 표준 CA 포트가 아니다.
외부 CA 요청은 `ca_fqdn:28140 → openvox-ca TG → 활성 CA:8140`으로 TCP passthrough한다. 추가 NLB/NIC는 필요 없다.
첫 단계에는 Compiler TG와 CA TG 모두 Server1을 등록하지만, 이중화 단계의 Compiler TG는 두 대, CA TG는 활성 한 대만 둔다.
CA health check의 포트는 backend 8140이며 28140으로 하지 않는다. TCP 성공만으로 CA 상태 복원/승계 완료를 판단하지 않는다.
NLB 28140은 TLS listener로 종료하지 않고 내장 CA 인증서 인증을 유지한다. 같은 서버로 반환되는 Proxy의 NLB hairpin도 검증한다.
Agent와 관리 서버는 ca_server·ca_port를 사용하고, Smart Proxy의 Puppet CA HTTP API는 puppet_url=https://ca_fqdn:28140을 사용한다.
이 값은 Proxy의 Puppet API에도 사용되므로 현재 공동 배치된 활성 CA의 Puppet API 접근·클래스 조회도 확인한다. CA를 전용 호스트로 분리할 때는 Proxy 기능 배치도 검토한다.

장애 시 기존 CA 차단 → CA 상태 복구·승계 → 발급/CRL/Proxy 검증 → CA TG 대상만 변경한다. DNS와 Compiler TG는 유지한다.
CA TG에 대기 서버를 미리 활성 대상으로 함께 등록하지 않는다. NLB는 CA 상태 동기화나 안전한 자동 승격을 제공하지 않는다.
`host_fqdn:8443 → 해당 Smart Proxy`는 Foreman이 직접 호출한다.
CA 서명용 개인키는 활성 CA와 보호된 백업에만 두며 NLB나 각 Compiler에 복제하지 않는다.

인증서·장애 예시는 [ACM과 내부 TLS](../architecture/ACM_AND_BACKEND_TLS.md), 복구 절차는 [장애 대응](../operations/FAILURE_RUNBOOK.md)을 참조한다.

근거: [AWS NLB Listener](https://docs.aws.amazon.com/elasticloadbalancing/latest/network/load-balancer-listeners.html),
[NLB SG](https://docs.aws.amazon.com/elasticloadbalancing/latest/network/load-balancer-security-groups.html),
[TG 속성](https://docs.aws.amazon.com/elasticloadbalancing/latest/network/edit-target-group-attributes.html).

설정 매개변수 근거: [puppet 모듈의 ca_port](https://github.com/theforeman/puppet-puppet/blob/master/manifests/init.pp), [Smart Proxy CA HTTP API의 puppet_url](https://github.com/theforeman/puppet-foreman_proxy/blob/master/templates/puppetca_http_api.yml.erb). 실제 설치할 모듈 버전에서도 옵션과 API 접근을 대조한다.

## 현재 공동 배치 CA와 후속 전용 서버

처음에는 Server1이 CA TG의 유일한 대상이다. Server2 도입 후에도 CA TG에는 활성 CA 한 대만 등록하며 Standby CA는 비활성이다.
EFS를 검증해 도입했다면 기존 CA 차단 후 같은 상태를 승계하고, 저장소 손상 때만 백업 복구로 분기한다.
CA2 SSH 스크립트에서 활성화·재시작·직접8140 검증을 완료한 다음 운영자가 API 또는 콘솔로 CA TG를 변경한다.
동일 NLB 전환에는 DNS·Agent 설정·일반 Compiler TG 변경이 필요 없다. 리전 DR은 별도 endpoint/DNS 전환을 포함한다.

추후 전용 CA 서버로 분리할 때도 CA TG 대상만 새 서버:8140으로 이전한다. CA 신원·최신 상태·서버 SAN과 Proxy CA/Puppet API 연동을 보존·검증한다.
SSM 없는 외부 Runner 자동화는 후속 구현이며 실제 순서·실패 기준은 [장애 대응](../operations/FAILURE_RUNBOOK.md)을 따른다.
