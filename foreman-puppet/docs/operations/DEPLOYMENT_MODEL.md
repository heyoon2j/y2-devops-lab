# 이미지·부트스트랩·지속 관리의 역할

설치 후 작업의 진입점은 [운영·관리 안내](README.md)다. 이 문서는 코드 배포와 지속 적용의 차이를 설명한다.

## 기본 방향

이 프로젝트의 목표는 시스템 설정을 처음 적용한 뒤에도 유지하는 것이다.
Puppet Agent가 주기적으로 Catalog를 받아 현재 상태와 비교하고, 필요한 변경만 적용한다.
파일이 관리 내용과 달라지면 복구하고, 이미 맞는 상태이면 변경하지 않는다.
현재 저장소에는 설치·설정 실행기와 Catalog 코드가 있다. 실제 설치·정기 서비스 활성화·실기 통합과 코드 배포 자동화는 아직 검증 전이다.
인증서의 실제 설정은 후속 단계로 두며 TLS를 끄는 변경은 하지 않는다.

| 단계 / 도구 | 담당할 작업 | 실행 시점 |
| --- | --- | --- |
| OS 이미지 빌드 | 부팅에 필요한 기반, 큰 패키지 등 사전 준비 | 새 이미지 버전 생성 시 |
| user-data | 고유 노드 신원·접속 설정, 중앙 환경 파라미터 전달, Agent 준비, Foreman 등록 및 Role 배정 | 인스턴스 최초 생성 시 |
| Foreman / Puppet | 패키지·설정 파일·커널 파라미터 유지 및 설정 변경 시 필요한 반영 | 최초 적용 + Agent 주기 실행 |
| Zabbix | 서비스 생존·응답 감시와 알림 | 별도 모니터링 주기 |
| Ansible 등 작업 자동화 | 순서가 필요한 배포, 점검, 마이그레이션, 계획된 재시작 등 | 운영자가 승인한 실행 시점 |

이미지에서 미리 넣은 설정을 Puppet에서도 관리할 수 있다. 이미지의 초기값을 같은
Puppet 정책과 일치시키고, 부팅 이후 해당 설정의 최종 관리 주체를 Puppet으로 정한다.
이미지 빌드 명령을 주기적으로 실행되는 `exec`로 그대로 옮기지 않는다.
패키지는 `package`, 파일은 `file` 등 상태 리소스로 표현한다.
서비스는 설정 변경 이벤트에 대한 reload/restart만 필요한 범위에서 수행한다.
`ensure => running`을 모든 서비스에 배정해 주기적인 자동 시작을 수행하지 않는다.
`exec`가 필요한 경우에는 현재 상태 검사와 재실행 조건을 따로 설계한다.

이미지 작업의 항목 목록은 제공됐고 [시스템 정책](../policy/SYSTEM_POLICIES.md)에 정리했다.
각 설정의 구체적 값과 원본 스크립트가 미정이어서 실제 시스템 정책 리소스 구현은 아직 진행 전이다. sysctl·limits·서비스·GPU 드라이버·MIG 등 구체적 요구를 받은 뒤
공통 Profile과 GPU/DB/Hadoop 선택 Profile의 범위를 정한다.

## Puppet 코드 배포와 Agent 적용은 별개

```mermaid
flowchart LR
    C["Git 변경 commit"] --> T["Catalog 검증"]
    T --> D["개발 Puppet Server\ndevelopment에 코드 배포"]
    D --> A["개발 Agent\n수동 1회 검증 / 실제 적용"]
    A --> V["Report 확인 / 두 번째 적용 무변경 확인"]
    V --> P["승인한 동일 commit\n운영 Compiler의 production에 배포"]
    P --> R["Agent 주기 실행\n변경 감지 및 유지"]
```

개발·운영 각각 LB + Server1 + 로컬 PostgreSQL로 시작하고, 2단계 RDS 이전 후 3단계에 기존 LB에 Server2를 추가한다.
개발·운영은 별도 환경으로 진행한다. [단계별 구축](../installation/PHASED_ROLLOUT.md) 참조.
RDS PostgreSQL Multi-AZ를 권장하며 ASG는 고도화로 미룬다.
운영의 여러 Compiler는 같은 코드 환경에 동일 commit을 제공하도록 배포한다.
처음에는 소수 검증 노드로 영향과 재시작 여부를 확인한 후 대상 범위를 넓힌다.
주기와 분산의 권장 초안은 30분 + splay이며 [Agent 실행 정책](AGENT_OPERATIONS.md)을 따른다.
실제 옵션과 시간 제한·변경 시간대는 설치 자동화 단계에서 검증한다.
서비스별 반영과 실패 처리 기준은 [서비스 설정 변경 정책](../policy/SERVICE_CHANGE_POLICY.md)을 따른다.

## 1회 실행도 가능한가

가능하다. Agent/Server 연결과 인증서가 준비된 테스트 노드에서 다음과 같이 실행할 수 있다.

```sh
# 예상 변경 확인: 실제 적용은 하지 않음
puppet agent --test --noop --detailed-exitcodes

# 한 번 적용하고 종료
puppet agent --test --detailed-exitcodes
```

한 번 실행하는 명령과 Agent 서비스의 주기 실행 여부는 별개다.
서비스나 스케줄러가 이미 동작하면 수동 실행 이후에도 자동 실행은 계속될 수 있다.
실제 적용의 종료 코드 `0`은 무변경 성공, `2`는 변경 성공이며 `4/6`은 실패를 포함한다.
noop 결과는 예상 변경이며 등록 완료나 실제 적용 성공으로 판정하지 않는다.

Puppet도 한 번만 실행할 수 있지만 자동 재실행이 없으면 이후 설정 이탈을 자동 복구하지 않는다.
Ansible도 반복 실행·스케줄링할 수 있고 많은 모듈이 멱등성을 지원한다.
따라서 두 도구를 각각 “무조건 지속성”, “무조건 일회성”으로 구분하지 않는다.
지속적으로 노드 상태를 유지할 현재 목적에는 Puppet Agent 서비스가 적합하고,
사람이 정한 시점에 여러 서버를 순서대로 작업하는 경우에는 Ansible이 유용하다.

## 공동 사용 규칙

- 같은 파일·sysctl·서비스 설정을 Puppet과 Ansible이 서로 다른 값으로 관리하지 않는다.
- Puppet 소유 설정을 Ansible이나 사람이 임시 변경하면 다음 Puppet 적용에서 복구될 수 있다.
- GPU 드라이버·커널·재부팅처럼 영향이 큰 변경은 버전·재시작·실행 시간 정책을 먼저 정한다.
- 등록 성공은 로컬 파일 대신 [최신 Facts/Report와 실행 결과](../architecture/LOOKUP_AND_REGISTRATION.md)로 확인한다.
- 코드 rollback이 데이터 마이그레이션이나 모든 패키지 변경을 자동 복원한다고 가정하지 않는다.

## 근거 문서

- [Puppet Agent 서비스](https://help.puppet.com/core/current/Content/PuppetCore/nix_agent_as_service.htm)
- [Puppet Agent 일회 실행 옵션](https://help.puppet.com/core/current/Content/PuppetCore/Markdown/agent.htm)
- [Ansible Playbooks와 멱등성](https://docs.ansible.com/projects/ansible/latest/user_guide/playbooks_intro.html)
