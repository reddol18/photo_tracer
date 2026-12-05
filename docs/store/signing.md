# 업로드 키 서명 (#39)

Play에는 업로드 키로 서명한 AAB만 올릴 수 있다. 키스토어와 비밀번호는 저장소에 넣지 않는다
(`app/android/.gitignore`가 `key.properties`, `*.jks`, `*.keystore`를 막는다).

## 1. 키스토어 만들기 (한 번만)

저장소 밖에 둔다. 제안 위치: `%USERPROFILE%\keys\photo_tracer\upload-keystore.jks`
(이 파일과 비밀번호를 잃으면 업로드 키 재설정을 Play에 요청해야 한다 — 따로 백업할 것)

```powershell
New-Item -ItemType Directory -Force "$env:USERPROFILE\keys\photo_tracer" | Out-Null
& "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -genkeypair -v `
  -keystore "$env:USERPROFILE\keys\photo_tracer\upload-keystore.jks" `
  -storetype JKS -keyalg RSA -keysize 2048 -validity 10000 -alias upload
```

비밀번호와 이름 등은 keytool이 물어본다. JAVA_HOME의 `C:\Program Files\Java\jdk-17\bin\keytool.exe`를 써도 된다.

## 2. `app/android/key.properties` 만들기

```properties
storePassword=<키스토어 비밀번호>
keyPassword=<키 비밀번호>
keyAlias=upload
storeFile=C:/Users/<사용자>/keys/photo_tracer/upload-keystore.jks
```

`storeFile`은 절대 경로로 쓴다(상대 경로는 `app/android/app/` 기준). 백슬래시 대신 `/`를 쓴다.

## 3. 빌드

```powershell
cd app; flutter build appbundle --release
```

- `key.properties`가 있으면 업로드 키로 서명한다.
- 없으면 debug 키로 서명하고 Gradle 설정 단계에서 경고를 남긴다. 그 AAB·APK는 adb 설치·시험용이고 Play에 올릴 수 없다.
- 서명 확인: `& "C:\Program Files\Android\Android Studio\jbr\bin\keytool.exe" -printcert -jarfile build\app\outputs\bundle\release\app-release.aab`
