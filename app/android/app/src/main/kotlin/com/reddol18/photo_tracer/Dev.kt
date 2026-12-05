package com.reddol18.photo_tracer

/**
 * 개발·평가용 파일 쓰기(앱 폴더 getExternalFilesDir의 얼굴 조각·평가 CSV·검색어 벡터)를 해도 되나.
 * 릴리스 빌드에서는 늘 false — 사용자 폰에 분석 결과 파일이 생기지 않게 한다(개인정보처리방침: 분석 결과는 앱 내부 DB에만).
 * 빌드 종류(debuggable)로 정해지므로 기기 상태나 파일로 켤 수 없다.
 * 예전 빌드가 남긴 파일은 분석 결과 지우기(Wipe.OUT_FILES)가 지운다.
 */
object Dev {
    val enabled: Boolean = BuildConfig.DEBUG
}
