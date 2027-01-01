# 리눅스 설치·설정·로그 경로

관리 서버 **Rocky Linux 9 x86_64 + RPM** 기준이다. 아래에서 프로젝트가 정한 경로와 패키지의 일반 기본 경로를 구분한다.
실제 설치 결과는 패키지 전체 버전·installer 설정에 따라 확인해 인수인계 기록에 남긴다. 아직 실기 설치 결과를 기록한 문서는 아니다.

## JSON의 참고용 경로 목록

`bootstrap/config/server/server_active.json`의 `directory_reference`에 서비스별 기본 경로를 모았다. 이 항목은 인수인계·구조 확인용이며 **설치 스크립트는 읽지 않는다**.
값을 바꿔도 디렉터리 생성·서비스 설정·파일 이동이 실행되지 않는다. `worktree_example`은 배치 예시이고 실제 저장소 위치를 설정하는 값이 아니다.
현재 새 입력에서 경로를 지정하는 항목은 service_tls_paths다. RPM·Agent 번들·공개키는 고정 위치에서 찾으며, 기존 repositories.local_path·repository_key_files는 호환용이다.
특히 인증서 사본을 변경할 때는 참고 목록 대신 `service_tls_paths`를 수정한다. 참고 목록은 기본값이므로 사용자 지정/설치 결과와 다를 수 있다.

## 작업 폴더와 설치 경로

| 구분 | 경로 예시 | 변경 방법 |
| --- | --- | --- |
| 저장소 작업 폴더 | /opt/foreman-puppet 또는 /data/foreman-puppet | 프로젝트 전체를 공백 없는 원하는 경로에 복사 |
| 설치 입력 | 작업 폴더/bootstrap/config/server/server_active.json | 직접 편집. 다른 파일이면 실행 시 --config 지정 |
| 반입 관리 서버 RPM | 작업 폴더/bootstrap/packages/rpm | 새 입력의 기본 고정 위치. 기존 repositories.local_path는 호환용 |
| 서비스 인증서 사본 | 아래 TLS 표 | service_tls_paths로 디렉터리 지정 |
| RPM 프로그램·기본 설정 | /usr·/etc·/opt/puppetlabs 등 | 패키지에 정해짐. 저장소 이동이나 JSON으로 설치 prefix를 변경하지 않음 |
| 원본 CA·노드 SSL | /etc/puppetlabs/... | 현재 실행기는 아래 고정 경로 사용. 이동은 별도 설계·복구 검증 필요 |

## 서비스별 경로

| 구성 요소 | 설정·실행 파일 | 로그·데이터 | 기준 |
| --- | --- | --- | --- |
| Foreman | /etc/foreman/settings.yaml, /usr/share/foreman | /var/log/foreman/production.log | RPM 일반 기본. DB 비밀번호 등 민감 설정 포함 가능 |
| Apache httpd | /etc/httpd/conf/, /etc/httpd/conf.d/ | /var/log/httpd/ | RPM 일반 기본. Foreman HTTP80·HTTPS443 vhost의 실제 파일명은 설치 후 확인 |
| Smart Proxy | /etc/foreman-proxy/settings.yml, /etc/foreman-proxy/settings.d/ | /var/log/foreman-proxy/proxy.log, /var/lib/foreman-proxy/ | RPM 일반 기본. Puppet CA HTTP API endpoint 설정도 확인 |
| foreman_puppet 플러그인 | rubygem-foreman_puppet RPM의 파일 목록으로 확인 | Foreman 로그 | Ruby/Gem 설치 하위 경로는 RPM release에 따라 실제 조회 |
| foreman-installer | /etc/foreman-installer/scenarios.d/foreman.yaml, foreman-answers.yaml | /var/log/foreman-installer/ | 현재 실행기의 scenario/answers 경로. answers는 root 소유0600·비밀값 보호 |
| 프로젝트 설치 실행기 | 작업 폴더/bootstrap/server/·lib/ | /var/log/foreman-openvox-bootstrap/ | 프로젝트가 관리하는 installer 실행 로그·이전 answers 백업 |
| OpenVox Server | /etc/puppetlabs/puppetserver/, /etc/sysconfig/puppetserver | /var/log/puppetlabs/puppetserver/, /opt/puppetlabs/server/data/puppetserver/ | RPM 일반 기본. JVM 실행 경로는 sysconfig의 JAVA_BIN 확인 |
| OpenVox Agent | /etc/puppetlabs/puppet/puppet.conf, /opt/puppetlabs/bin/puppet | 실제 logdir·vardir는 puppet config print로 확인 | 현재 설정 경로. Agent 정기 실행 서비스는 보통 puppet.service |
| Puppet 환경 코드 | /etc/puppetlabs/code/environments/ | 개발·운영별 manifests·data·site-modules | 일반 기본. environmentpath 실제 값을 확인하고 검증 commit을 코드 배포 절차로 반영 |
| 로컬 PostgreSQL16 | 일반 AppStream 기본 /var/lib/pgsql/data/ 안의 postgresql.conf·pg_hba.conf | 같은 PGDATA의 DB 데이터, PostgreSQL journal 및 설정된 로그 | PGDATA 실제 값 확인. DB가 실행 중인 디렉터리를 단순 복사해 백업하지 않음 |
| OS Ruby | 보통 /usr/bin/ruby | OS RPM 관리 | Foreman·Proxy의 Ruby/Gem은 RPM 의존성으로 관리 |
| OpenVox 내장 Ruby | /opt/puppetlabs/puppet/bin/ruby | openvox-agent RPM 관리 | 프로젝트의 config/CA 처리에 사용 |
| OpenJDK21 | /usr/lib/jvm/ 아래 실제 설치 버전 | java-21-openjdk-headless RPM 관리 | JAVA_BIN은 실제 /bin/java 경로. 글로벌 alternatives와 서비스 설정을 구분 |

## 인증서·개인키 경로

기본 내부 연동은 **OpenVox 내장 CA가 발급한 해당 서버의 인증서**를 재사용한다. NLB 웹용 ACM과 패키지 서명 GPG 키는 별도다.

| 용도 | 현재 경로 | 관리 방식 |
| --- | --- | --- |
| CA 전체 상태 | /etc/puppetlabs/puppetserver/ca/ | CA 서명 키·CA 인증서·CRL·일련번호·발급/폐기 기록을 일관되게 백업·복구 |
| CA 서명용 개인키 | 위 디렉터리의 ca_key.pem | 활성 CA와 보호된 백업에만 유지. Foreman·Proxy·NLB에 배포하지 않음 |
| 원본 노드 CA 인증서 | /etc/puppetlabs/puppet/ssl/certs/ca.pem | ca-init 결과. 내장 CA 지문 확인 |
| 원본 서버 인증서 | /etc/puppetlabs/puppet/ssl/certs/foreman.zootopia.test.internal.pem | puppet_certname에 따라 파일명 결정. 서버·공통 서비스 DNS SAN 포함 |
| 원본 서버 개인키 | /etc/puppetlabs/puppet/ssl/private_keys/foreman.zootopia.test.internal.pem | 원본 권한을 넓히지 않고 Puppet이 사용 |
| Foreman CA·서버 인증서 사본 | /etc/pki/tls/certs/foreman-openvox-ca.pem, foreman-openvox.pem | 기본 root:root 0644 |
| Foreman 서버 개인키 사본 | /etc/pki/tls/private/foreman-openvox.key | 기본 root:root 0600 |
| Proxy CA·서버 인증서 사본 | /etc/foreman-proxy/openvox-ca.pem, openvox-cert.pem | 기본 root:foreman-proxy 0640 |
| Proxy 서버 개인키 사본 | /etc/foreman-proxy/openvox-key.pem | 기본 root:foreman-proxy 0640. HTTPS와 CA API 클라이언트가 사용 |
| 패키지 서명 공개키 | 작업 폴더/bootstrap/config/keys/ | RPM 출처·서명 검증용. 서비스 TLS 인증서가 아님 |
| NLB 웹 인증서 | AWS ACM의 인증서 ARN | 호스트 파일 경로가 아님. NLB TLS443에 연결 |

사용자 지정 사본 경로는 server.json의 다음 두 디렉터리를 변경한다.

```json
"service_tls_paths": {
  "foreman_directory": "/etc/pki/tls",
  "proxy_directory": "/etc/foreman-proxy"
}
```

foreman_directory 아래 certs/·private/, proxy_directory 자체를 미리 준비한다. root 소유·타 사용자 쓰기 금지와 Proxy 그룹의 상위 경로 탐색 권한을 확인한다.
SELinux 사용자 경로는 적절한 fcontext 정책을 사전에 등록·검증한다. 실행기의 restorecon은 등록된 파일 context를 복원할 뿐 새 접근 정책을 만들지 않는다.
원본 노드 인증서가 갱신되면 서비스 사본도 다시 배포·검증하고 각 서비스가 새 인증서를 읽도록 승인된 변경 절차로 reload/restart해야 한다. 자동 갱신·사본 동기화가 구현됐다고 가정하지 않는다.
기존 인증서의 SAN이 부족하면 기존 CA를 유지한 채 노드 인증서를 재발급한다. 새 CA 생성으로 해결하지 않는다.

## 실제 서버에서 확인하는 명령

아래는 조회 명령이다. 인증서 개인키·비밀번호 내용을 출력해 공유하지 않는다.

```sh
# 해당 RPM이 설치한 실제 파일 위치
rpm -ql foreman foreman-proxy rubygem-foreman_puppet
rpm -ql openvox-server openvox-agent java-21-openjdk-headless

# 서비스 unit 파일·실행 사용자/그룹·실행 명령
systemctl list-unit-files 'foreman*' 'httpd*' 'puppet*' 'postgresql*'
systemctl show foreman foreman-proxy httpd puppetserver puppet postgresql \
  -p FragmentPath -p User -p Group -p ExecStart

# Puppet이 실제로 읽는 경로와 접속 설정
/opt/puppetlabs/bin/puppet config print confdir ssldir vardir logdir environmentpath --section main
/opt/puppetlabs/bin/puppet config print server serverport ca_server ca_port certname --section agent

# 파일·상위 경로 권한 및 SELinux context 확인
namei -l /etc/foreman-proxy/openvox-key.pem
ls -lZ /etc/foreman-proxy/openvox-key.pem /etc/pki/tls/private/foreman-openvox.key

# PostgreSQL 설치·초기화 후 실제 데이터 경로
sudo -u postgres psql -Atc 'SHOW data_directory;'
```

인수인계에는 실제 경로·전체 RPM 버전·서비스 계정·권한·SELinux 정책·배포 commit·백업 위치·갱신/복구 담당을 남긴다.
[NLB/포트](../installation/NLB_CONFIGURATION.md), [설치 상세](../../bootstrap/REFERENCE.md#작업-폴더와-인증서-경로), [장애 대응](FAILURE_RUNBOOK.md)을 함께 확인한다.

## CA 상태의 EFS 배치 계획

현재 bootstrap은 로컬 CA 경로를 사용한다. EFS Regional 도입은 미구현이며 실제 cadir 기본 경로 `/etc/puppetlabs/puppetserver/ca`에 기존 전체 상태를 보존하는 마운트 구성을 검증한다.
예상 filesystem/access point가 없으면 CA 기동/초기화를 막고 빈 로컬 경로로 대체하지 않는다. 권한·SELinux·서비스 시작 순서와 EFS 외부 백업을 함께 검증한다.
`/etc/puppetlabs/puppet/ssl` 전체를 두 프로세스가 쓰기 공유하지 않도록 설계한다. 현재 선택은 관리 서버 leaf 인증서·개인키를 공유하는 것으로, EFS의 승인 leaf 자료를 설치기의 해당 SSL 경로에 배치하는 마운트/배포 절차는 별도 구현이다. JSON의 directory_reference를 바꾸는 것만으로 마운트·서비스 설정이 적용되지 않는다.
현재 CA는 관리 서버 공동 배치이며 추후 전용 서버로 분리한다. 상태 승계·역할 변경·TG 전환의 기준은 [장애 대응](FAILURE_RUNBOOK.md)이다.
