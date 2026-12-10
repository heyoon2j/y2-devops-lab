# Puppet 코드 구성

[운영·관리 안내](README.md)에서 이 문서의 작업 위치를 확인한다.


현재 신규 Role 기준은 [서버 Role 구성](../policy/ROLES.md)이다. 기존 GPU 흐름은 호환 예제로 유지한다.
## 디렉터리

```text
foreman-puppet/                         # Puppet 코드 환경 하나의 루트
├── README.md                           # 전체 아키텍처와 등록 입력·Facts 규약
├── environment.conf                    # manifest 위치와 모듈 검색 경로
├── manifests/                          # 환경에 진입할 때 읽는 Puppet 선언
│   └── site.pp                         # 노드 기본 선언; Class 배정은 Foreman ENC 담당
├── hiera.yaml                          # 설정 데이터 조회 순서 정의
├── data/                               # 코드에서 분리한 설정값(YAML)
│   ├── common.yaml                     # 모든 환경에 공통인 기본값
│   ├── csp/                           # CSP별 데이터: aws.yaml, gcp.yaml, kc.yaml
│   └── deploy_env/                     # deploy_env ENC 파라미터에 따른 환경별 데이터
│       ├── dev.yaml                    # 개발 환경의 덮어쓰기 값
│       └── prd.yaml                    # 운영 환경의 덮어쓰기 값; 현재 공통값 상속
├── site-modules/                       # 이 프로젝트가 직접 작성한 Puppet 모듈
│   ├── role/                           # 서버의 목적을 묶는 모듈
│   │   └── manifests/                  # 호스트에 배정할 최종 Role
│   │       ├── base.pp                 # role::base: 일반 서버
│   │       ├── unmanaged.pp            # 미관리 분류; puppet_managed=false 필수
│   │       ├── devops.pp               # 공통 + DevOps Profile
│   │       ├── data_infra.pp           # 공통 + 데이터인프라팀 Profile
│   │       └── gpu_svr.pp              # role::gpu_svr: 공통 + GPU 시스템 Profile
│   └── profile/                        # 패키지 등 기능별 설정을 묶는 모듈
│       ├── files/
│       │   └── validate-sshd-config.rb  # Agent에서 조합 설정을 검사하는 Ruby 코드
│       ├── templates/
│       │   └── sshd.conf.epp            # 세 SSH 옵션의 설정 파일 템플릿
│       └── manifests/                  # 실제 Puppet Class 정의(.pp)
│           ├── base.pp                 # 환경·OS·아키텍처 검증 및 하위 Profile 포함
│           ├── management.pp          # Foreman Boolean puppet_managed 검증
│           ├── ssh.pp                # SSH drop-in·조합 검증·변경 시 반영, 기본 비활성
│           ├── services.pp            # Hiera의 서비스별 정책으로 제어 리소스 생성
│           ├── service_control.pp     # systemd 상태/변경 반영, 시간 제한
│           ├── devops.pp              # DevOps 시스템 설정 확장 지점
│           ├── data_infra.pp          # 데이터인프라팀 시스템 설정 확장 지점
│           ├── gpu_system.pp           # GPU 시스템 설정 확장 지점; 현재 변경 리소스 없음
│           ├── packages.pp             # Hiera에서 받은 패키지 설치 목록 적용
│           └── example_file.pp         # Hiera 예시 파일 생성·이전 진단 파일 삭제
├── docs/                               # 상세 운영·설계 설명
│   ├── PUPPET_CODE.md                  # 이 문서: 디렉터리·Class·Hiera 사용법
│   ├── SSH_PROFILE.md                  # SSH 요청값·검증·반영·활성화 전제조건
│   ├── ENVIRONMENTS.md                 # Host Group과 Puppet 코드 환경 매핑
│   ├── HA_AND_CERTIFICATES.md          # 개발 단일 서버 → 운영 HA 및 사내 인증서
│   ├── WALKTHROUGH.md                  # 실제 파일과 흐름을 연결한 그림
│   ├── LOOKUP_AND_REGISTRATION.md      # 조회 관계와 등록 성공 판정 기준
│   └── DEPLOYMENT_MODEL.md             # 이미지·user-data·Puppet·Ansible 역할
├── Gemfile                             # 로컬 검증에 필요한 Ruby gem 목록
├── Gemfile.lock                        # 검증용 gem 버전 고정
└── tests/                              # 실제 설정 적용 없이 코드 검증
    └── catalog_test.rb                 # Catalog 컴파일·Hiera·입력 검증 테스트
```

`foreman-puppet/`의 내용이 Puppet 코드 환경 하나의 루트다.
Puppet Server의 `/etc/puppetlabs/code/environments/development/`와
`/etc/puppetlabs/code/environments/production/`에 각각 검증할 코드와 승인된 코드를 배포한다.
저장소 전체를 이 경로에 복사하지 않고 이 하위 디렉터리의 내용만 배포한다.
Puppet Environment는 코드 버전 선택이고 `deploy_env`는 호스트의 환경 파라미터다.
등록 단계에서 두 값을 함께 지정하고, 공통 Role이 매핑 일치 여부를 검증한다.
상세 매핑은 [Host Group과 코드 환경](../architecture/ENVIRONMENTS.md)을 참고한다.

## Site와 Foreman 분류

`manifests/site.pp`에는 기본 노드 선언만 둔다. Foreman ENC가 적용할 Class를 결정한다.
Foreman의 `aws`, `gcp`, `kc` Host Group은 CSP만 표현한다. 그룹에는 Class를 배정하지 않고
각 호스트에 [서버 Role 구성](../policy/ROLES.md)의 Role 하나를 배정한다.
Foreman Boolean `puppet_managed`가 필수이며 false이면 Role/Profile의 작업 리소스를 건너뛴다.
Class가 배정되지 않은 호스트의 Catalog에는 이 프로젝트의 관리 리소스가 없다.

| Host Group | 호스트별 배정할 Role | Puppet Environment |
| --- | --- | --- |
| `aws` | 서버 Role 구성표에서 하나 선택 | 호스트별 `development` 또는 `production` |
| `gcp` | 서버 Role 구성표에서 하나 선택 | 호스트별 `development` 또는 `production` |
| `kc` | 서버 Role 구성표에서 하나 선택 | 호스트별 `development` 또는 `production` |

CSP 이름을 Fact로 추가하거나 `deploy_env`로부터 Host Group을 추정하지 않는다.
Foreman Host Group의 `csp=aws/gcp/kc` 파라미터를 ENC로 전달한다.
Hiera는 이 최상위 파라미터로 CSP별 데이터를 선택한다. 노드의 CSP Fact를 요구하지 않는다.

## Classes

| Class | 책임 |
| --- | --- |
| `role::base` | 일반 서버 역할. `profile::base` 포함 |
| `role::unmanaged` | 미관리 분류. Boolean puppet_managed=false 필수, 작업 Profile 없음 |
| `role::devops` | 공통 + profile::devops, 팀별 추가 작업 없음 |
| `role::data_infra` | 공통 + profile::data_infra, 팀별 추가 작업 없음 |
| `role::gpu_svr` | GPU 서버 역할. `profile::base`, `profile::gpu_system` 포함 |
| `profile::gpu_system` | GPU용 OS 정책 확장 지점. 현재 변경 리소스 없음 |
| `profile::management` | 전체 적용·제외를 위한 Boolean ENC 파라미터 검증 |
| `profile::services` | Hiera units로 명시한 서비스만 제어. 기본 빈 매핑 |
| `profile::service_control` | 상태 정책과 파일 변경 이벤트를 시간 제한 명령으로 적용하는 정의 리소스 |
| `profile::base` | 환경·OS·아키텍처 검증 및 하위 Profile 포함 |
| `profile::packages` | Hiera의 패키지 목록을 `ensure => installed`로 관리 |
| `profile::example_file` | Hiera 예시 파일 생성·이전 진단 파일 삭제 |

`csp` ENC 파라미터는 `aws/gcp/kc`, `deploy_env` ENC 파라미터는 `dev/prd`만 허용한다.
지원 코드 범위는 Ubuntu 20.04·22.04·24.04·26.04(`amd64/arm64`), Rocky 8·9와 Amazon Linux 2·2023(`x86_64/aarch64`)다. 실제 패키지/OS 적용은 [호환성 문서](../installation/OS_COMPATIBILITY.md)의 별도 검증 대상이다.
`development ↔ dev`, `production ↔ prd` 매핑도 검증한다.
지원하지 않는 조합은 컴파일을 거부한다. 실제 Agent의 OS 지원은 설치 단계에서 별도 검증한다.

`gpu.present`와 `gpu.mig.configured`는 Foreman의 관측 정보다. 기본 Role은 이 Fact의 유무와 값에
따라 MIG를 생성·삭제하거나 GPU 드라이버를 변경하지 않는다. 수집기는 후속 단계에서 구현한다.
deploy_env/team/dr_site는 Foreman 최상위 ENC 파라미터이며 외부 Facts 파일로 배포하지 않는다.

## Host Group에 여러 Role을 배정할 수 있는가?

기술적으로 가능하다. Foreman은 Host Group에 여러 Puppet Classes를 연결할 수 있고,
`role::*`는 Puppet의 일반 Class에 붙인 명명 규약이다. 노드당 Role 하나는 설계 관례이며
Foreman이나 현재 코드가 자동으로 강제하는 제약은 아니다.

그러나 Host Group에 배정한 Classes는 그 그룹에 속한 호스트들에 공통 적용된다.
`aws` 그룹에 `role::web`과 `role::database`를 모두 넣으면 개별 웹/DB 서버를 구분하는
분류가 아니라 해당 그룹의 호스트가 두 역할을 모두 받는 분류가 된다.

현재 신규 Role은 `role::base`, `role::unmanaged`, `role::devops`, `role::data_infra`다. 기존 `role::gpu_svr`는 호환용으로 유지한다.
각 호스트에 하나를 명시적으로 배정하고 CSP 그룹에는 Role을 배정하지 않는다.
GPU 서버에 `role::base`를 추가로 배정할 필요는 없다. `role::gpu_svr`도 공통
`profile::base`를 포함한다. 이 단일 Role 규칙은 운영 규약이며 코드에서 강제하지 않는다.

```puppet
class role::gpu_svr {
  include profile::base
  include profile::gpu_system
}
```

`profile::gpu_system`은 현재 빈 확장 지점이다. GPU 드라이버·커널·MIG 정책이
확정되면 필요한 시스템 설정을 추가한다. GPU/MIG Facts가 없거나 GPU가 없는 것으로
표시되어도 지금은 공통 Catalog 컴파일을 막지 않으며 GPU 설정을 자동 변경하지 않는다.
DB·Hadoop 등 필요가 생기면 기능별 Profile을 추가하고 필요한 Role에서 포함한다.
같은 sysctl·limits·패키지 리소스를 여러 Profile에서 중복 소유하지 않도록 설계한다.

서로 다른 Classes가 같은 리소스를 중복 선언하거나 서비스 설정·파라미터를 다르게
관리하면 충돌할 수 있다. 여러 Role을 배정할 경우에는 최종 Catalog를 검증해야 한다.

- [Puppet: Configuring roles and profiles](https://help.puppet.com/core/current/Content/PuppetCore/configuring_roles_and_profiles.htm)
- [Foreman: Host Group Puppet Classes API](https://apidocs.theforeman.org/foreman/2.3/apidoc/v2/hostgroup_classes.html)

## Hiera

조회 우선순위는 다음과 같다.

1. `data/csp/%{::csp}/%{::deploy_env}.yaml` (필요할 때 생성)
2. `data/csp/%{::csp}.yaml`
3. `data/deploy_env/%{::deploy_env}.yaml`
4. `data/common.yaml`

Class의 자동 파라미터 조회(APL)로 `profile::packages::packages`를 주입한다.
동일한 키는 첫 번째로 발견한 값을 사용한다. 배열도 통째로 교체하므로,
환경별 파일에서 패키지 목록을 덮어쓸 때는 필요한 공통 패키지를 모두 포함한다.

개발·운영 모두 공통 패키지 `ca-certificates`, `curl`을 사용한다.
`dev.yaml`, `prd.yaml`은 현재 빈 매핑이며 공통값을 상속한다.

파일 생성 예시는 `common.yaml`에 다음과 같이 둔다.

```yaml
profile::example_file::content: "echo xxx\n"
```

관리 대상 Role은 공통 Profile을 통해 `/etc/foreman-puppet/example.txt`를 `root:root`, `0644`로 관리한다.
파일 내용은 줄바꿈으로 끝나는 `echo xxx` 문자열이다. 셸 명령을 실행하지 않는다.
이 값을 환경별 YAML에 정의하면 해당 환경에서만 공통값을 덮어쓴다.

패키지 버전은 고정하지 않으며 패키지 저장소 접근은 배포 환경에서 준비한다.
이미 설치된 패키지를 최신 버전으로 강제 업그레이드하거나, 목록 밖의 패키지를 제거하지 않는다.
위 패키지 목록은 초기 기준이므로 실제 운영 정책에 맞게 Hiera에서 조정한다.
Hiera 데이터에 등록 토큰이나 비밀번호를 저장하지 않는다.

## Foreman 연결 순서

처음에는 [1단계 단일 개발 서버](../installation/PHASED_ROLLOUT.md)를 사용하고 이후 RDS·LB·두 번째 EC2로 확장한다.

1. 개발 NLB와 EC2 1대에 로컬 PostgreSQL·Foreman·Compiler·Smart Proxy를 구성한 뒤,
   NLB ACM·내부 서비스 인증서·Agent 내장 CA의 신뢰와 ENC/Facts/Report 연동을 준비한다.
2. Foreman 전역 Boolean `puppet_managed=true`를 준비한다. 개발 단계에서는 development 코드를 배포하고 Classes를 가져온다.
   운영 HA 구축 시 production을 배포하고 해당 환경의 Classes도 가져온다.
3. `aws/gcp/kc` Host Group에 같은 값의 `csp` 파라미터를 설정하고, Class는 배정하지 않는다.
   호스트에 [서버 Role 구성](../policy/ROLES.md)의 Role 하나를 배정한다.
   Host Group의 Puppet Environment는 비워 두고 등록 시 호스트별로 명시한다.
4. Profile Class는 Role을 통해 포함한다. Hiera로 관리할 파라미터의 Foreman override는 비워 둔다.
5. 등록 절차에서 호스트의 Puppet Environment와 Agent 코드 환경을 맞추고,
   user-data API로 deploy_env 등 중앙 파라미터를 등록하고, Agent 설치와 인증서 승인 절차를 진행한다. 외부 환경 Fact 파일을 만들지 않는다.
6. 개발 노드에서 첫 적용 및 두 번째 적용의 멱등성을 확인한 뒤 운영에 적용한다.

## 로컬 검증

Ruby와 Bundler가 있는 개발 환경에서 실행한다. 검증 기준 Puppet 버전은 8.10.0이며
의존성은 `Gemfile.lock`으로 고정한다. 실제 배포 버전의 호환성은 별도로 확인한다.

```sh
cd foreman-puppet
bundle install
bundle exec ruby tests/catalog_test.rb
bundle exec ruby tests/service_policy_test.rb
bundle exec ruby tests/ssh_profile_test.rb
```

catalog_test는 임시 코드 환경에서 Catalog를 컴파일한다. service_policy_test는 임시 파일과
가짜 systemctl에만 적용한다. 실제 패키지나 `/etc`, systemd 서비스는 변경하지 않는다.
다음 항목을 확인한다.

- 두 Role·두 환경·세 CSP·여덟 OS 버전·OS별 두 아키텍처·GPU 상태의 960개 조합에서 Hiera와 예시 파일 생성
- 임시 데이터로 CSP+환경 → CSP → 환경 → 공통 우선순위 검증
- `role::gpu_svr`에만 GPU Profile이 포함되고 공통 패키지·예시 파일이 중복 없이 생성되는지 확인
- GPU/MIG Facts가 없는 초기 노드의 컴파일
- Foreman Class가 배정되지 않은 노드의 무변경 Catalog
- 중앙 deploy_env 파라미터 누락·잘못된 값·경로 형태 값, 지원하지 않는 OS·버전·아키텍처의 컴파일 거부
- deploy_env 파라미터와 Puppet 코드 환경의 불일치 및 지원하지 않는 코드 환경 거부
- 전체/Profile/서비스 제외, Boolean 타입, Hiera 정책 전달
- 파일 변경 이벤트·멱등성·preserve/running/stopped·검증 실패·시간 초과·재시도 없음

실제 Foreman API 등록, GPU/MIG 하드웨어 탐지, Ubuntu Agent의 리소스 적용·멱등성은
이 컴파일 검증에 포함되지 않는다.

[SSH Profile](../policy/SSH_PROFILE.md)은 별도 EPP와 Ruby 검증기를 사용한다. 실제 OS에서 접속 검증 전까지 비활성이다.
