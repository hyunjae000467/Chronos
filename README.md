# CHRONOS SYSTEM

## 초기 환경 설정 (외부 Windows 배포 시)

다른 Windows PC에서 처음 실행할 때는 프로젝트 폴더의 `install-dependencies.bat`를 더블클릭하여 필수 런타임(Node.js, Python 3)을 확인하고 자동 설치할 수 있습니다. (상태만 점검하려면 `install-dependencies.bat -CheckOnly` 실행)

## 의존성(Dependency) 목록

### 필수 외부 런타임
- **Node.js (v16 이상, LTS 권장)**: 로컬 웹 서버(`server.js`) 및 런처(`AdmissionArchive.exe`) 실행에 필요합니다. 외부 npm 패키지는 사용하지 않습니다.
- **Python 3 (3.8 이상)**: `source/` 폴더의 `.xlsb` 파일에서 결과 시트를 읽을 때(`scripts/read-xlsb-results.py`) 필요합니다. `pip` 추가 설치 없이 Python 표준 라이브러리만 사용합니다.

### Windows 기본 내장 요소 (별도 설치 불필요)
- **Windows PowerShell 5.1 & .NET `System.IO.Compression.FileSystem`**: `scripts/read-source-dates.ps1`에서 `.xlsb` 내부 기준 날짜를 읽을 때 사용합니다.
- **.NET Framework 4.x (`v4.0.30319`)**: `AdmissionArchive.exe` 런처 실행 및 재빌드(`build-exe.ps1`)에 사용합니다.
- **웹 브라우저 (Microsoft Edge 등)**: `http://127.0.0.1:4173` 접속용입니다.

### 프로젝트 내 포함(번들) 요소
- **pyxlsb (`1.0.10`)**: `scripts/vendor/pyxlsb`에 포함되어 있으므로 별도 `pip install`이 필요하지 않습니다. (LGPL-3.0 라이선스 포함)
- **NanumGothic 폰트 4종**: `assets/fonts/`에 포함되어 오프라인에서도 동일하게 표시됩니다.
- **Microsoft Excel**: 필요하지 않습니다. XLSB에 저장된 셀 값만 읽기 전용으로 읽으며 Excel이나 매크로를 실행하지 않습니다.

### 선택 사항
- **Chrome / Edge (개발자 모드)**: `jinhak-collector/` 진학사 합격예측 로컬 수집기 확장 프로그램을 사용하는 경우에만 필요합니다.

## 실행

프로젝트 폴더에서 `AdmissionArchive.exe` 또는 `start.ps1`을 실행하거나 PowerShell에서 `node server.js`를 입력한 뒤 `http://127.0.0.1:4173`을 엽니다. 서버는 터미널에서 `Ctrl+C`로 종료합니다.

## 저장 및 백업

모든 결과 파일과 즐겨찾기는 프로젝트 폴더의 `data/archive.json`에 저장됩니다. 이 파일을 복사해 백업할 수 있습니다. 홈 화면의 **JSON 백업 불러오기**는 이전 버전에서 내보낸 파일별 JSON도 복원합니다.

## 검색과 즐겨찾기

결과 파일 화면의 학교 검색으로 대학을 찾고, 학교 카드의 별표를 눌러 즐겨찾기에 추가합니다. 대학 페이지에서도 학과 별표를 눌러 즐겨찾기에 추가할 수 있습니다. 선택한 파일의 사이드바에서 즐겨찾기 목록을 확인합니다.
