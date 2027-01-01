# Agent 반입 번들

packages/agent/<OS>-<버전>-<아키텍처>/에 Agent와 의존성 RPM 또는 DEB, SHA256SUMS를 넣는다. 관리 서버 rpm/과 섞지 않는다. 실제 파일은 Git에서 제외된다.
선택한 Agent JSON의 os 값을 기준으로 해당 폴더를 자동 선택한다. JSON에는 packages 경로를 쓰지 않는다.
승인한 SHA256SUMS 자체의 해시는 bootstrap/config/agent/<플랫폼>.manifest.sha256에 64자리 hex 한 줄로 기록한다. 번들 안의 파일 존재만으로 신뢰하지 않는다.
[설치 상세](../../REFERENCE.md#고정-파일-위치와-검증값)를 따른다.
