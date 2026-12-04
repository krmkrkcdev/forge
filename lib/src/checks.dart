import 'dart:io' as io;

import 'package:yaml/yaml.dart';

import 'finding.dart';
import 'font_glyphs.dart';
import 'project.dart';

/// Mağaza hazırlık denetimleri.
///
/// Buradaki her kural, gerçek bir yayında karşılaşılmış bir engelden
/// türetilmiştir. Yeni bir tuzağa düştüğünüzde çözümü buraya kural olarak
/// ekleyin — bir daha aynı yerde takılmazsınız.
typedef Check = Finding? Function(FlutterProject project);

const List<Check> allChecks = [
  _versionFormat,
  _androidReleaseSigning,
  _androidInternetPermission,
  _androidFastlaneOpenTestingTrack,
  _androidFastlaneCwdRelativeBuildPath,
  _iosExportCompliance,
  _iosPrivacyManifest,
  _iosPrivacyManifestRegistered,
  _iosPermissionStrings,
  _iosSigningTeam,
  _iosIpadOrientations,
  _secretsNotIgnored,
  _bundleIdMatch,
  _defaultBundleId,
  _launcherIcon,
  _launcherIconSource,
  _appDescription,
  _cleartextTrafficInRelease,
  _admobAppIdMissing,
  _admobTestApplicationId,
  _admobConsentMissing,
  _iosSkAdNetwork,
  _iosTrackingUsageDescription,
  _iosAttNeverRequested,
  _iosAttPackageUnused,
  _privacyManifestIgnoresAds,
  _privacyManifestTrackingDomains,
  _bundledFontMissingTurkish,
  _audioContextInvalidOnIos,
];

List<Finding> runChecks(FlutterProject project) {
  final findings = <Finding>[];
  for (final check in allChecks) {
    final finding = check(project);
    if (finding != null) findings.add(finding);
  }
  // Önce engeller, sonra uyarılar.
  findings.sort((a, b) => a.severity.index.compareTo(b.severity.index));
  return findings;
}

// --------------------------------------------------------------- sürümleme

Finding? _versionFormat(FlutterProject p) {
  final version = p.versionValue;
  if (version == null) {
    return const Finding(
      id: 'version-missing',
      severity: Severity.blocker,
      platform: Platform.both,
      title: 'pubspec.yaml içinde version satırı yok',
      why: 'Build numarası hem iOS (CURRENT_PROJECT_VERSION) hem Android '
          '(versionCode) için buradan gelir. Yayın akışı bu satır olmadan '
          'başlayamaz.',
      fix: 'pubspec.yaml içine ekleyin:  version: 1.0.0+1',
      autoFixable: true,
    );
  }
  if (!version.contains('+')) {
    return Finding(
      id: 'version-no-build-number',
      severity: Severity.blocker,
      platform: Platform.both,
      title: 'Sürümde build numarası yok: "$version"',
      why: 'Mağazalar aynı build numarasını iki kez kabul etmez. Build '
          'numarası olmadan yayın betiği hiç başlamaz.',
      fix: 'Biçimi düzeltin:  version: $version+1',
      autoFixable: true,
    );
  }
  return null;
}

// ----------------------------------------------------------------- Android

Finding? _androidReleaseSigning(FlutterProject p) {
  if (!p.hasAndroid) return null;

  final usesDebugSigning = p.contains(
        'android/app/build.gradle.kts',
        'signingConfigs.getByName("debug")',
      ) ||
      p.contains('android/app/build.gradle', "signingConfigs.debug");

  final hasKeyProperties = p.exists('android/key.properties');
  final readsKeyProperties = p.contains('android/app/build.gradle.kts', 'key.properties') ||
      p.contains('android/app/build.gradle', 'key.properties');

  if (!readsKeyProperties && usesDebugSigning) {
    return const Finding(
      id: 'android-debug-signing',
      severity: Severity.blocker,
      platform: Platform.android,
      title: 'Sürüm derlemesi debug anahtarıyla imzalanıyor',
      why: 'Play Console debug anahtarıyla imzalanmış paketi reddeder. '
          'Bunu ancak tam bir build ve yükleme turunu harcadıktan sonra '
          'öğrenirsiniz.',
      fix: 'android/app/build.gradle.kts içinde imzalamayı '
          'android/key.properties dosyasından okuyun. Anahtar deposunu '
          'keytool ile bir kez üretip GÜVENLE YEDEKLEYİN — kaybederseniz '
          'uygulamanın güncellemesini bir daha yükleyemezsiniz.',
    );
  }

  if (readsKeyProperties && !hasKeyProperties) {
    return const Finding(
      id: 'android-key-properties-missing',
      severity: Severity.warning,
      platform: Platform.android,
      title: 'android/key.properties bulunamadı',
      why: 'Yapılandırma hazır ama anahtar dosyası yok; sürüm derlemesi '
          'debug anahtarına düşer ve Play Store kabul etmez.',
      fix: 'android/key.properties.example dosyasını kopyalayıp doldurun.',
    );
  }
  return null;
}

Finding? _androidInternetPermission(FlutterProject p) {
  if (!p.hasAndroid) return null;
  final manifest = p.androidManifest;
  if (manifest == null) return null;

  // Ağ kullanan bir paket var mı?
  final pubspec = p.pubspec ?? '';
  final usesNetwork = ['http:', 'dio:', 'web_socket', 'grpc', 'firebase']
      .any(pubspec.contains);
  if (!usesNetwork) return null;

  if (!manifest.contains('android.permission.INTERNET')) {
    return const Finding(
      id: 'android-internet-permission',
      severity: Severity.blocker,
      platform: Platform.android,
      title: 'Ana manifestte INTERNET izni yok',
      why: 'Flutter bu izni yalnızca debug/profile derlemelerine kendiliğinden '
          'ekler. Ana manifestte yoksa ağ istekleri SADECE sürüm derlemesinde '
          'sessizce başarısız olur — bulunması en zor hata türlerinden biri.',
      fix: 'android/app/src/main/AndroidManifest.xml içine ekleyin:\n'
          '  <uses-permission android:name="android.permission.INTERNET"/>',
      autoFixable: true,
    );
  }
  return null;
}

Finding? _cleartextTrafficInRelease(FlutterProject p) {
  if (!p.hasAndroid) return null;
  final manifest = p.androidManifest;
  if (manifest == null) return null;

  if (manifest.contains('android:usesCleartextTraffic="true"')) {
    return const Finding(
      id: 'android-cleartext-release',
      severity: Severity.warning,
      platform: Platform.android,
      title: 'Ana manifest düz metin (HTTP) trafiğine izin veriyor',
      why: 'Sürüm derlemesinde tüm trafiğin şifresiz gitmesine izin verilir. '
          'Geliştirme için gerekiyorsa bu ayar debug manifestinde olmalı.',
      fix: 'usesCleartextTraffic satırını ana manifestten kaldırın; yerel '
          'sunucuya bağlanmak için android/app/src/debug/ altında '
          'network_security_config.xml kullanın.',
    );
  }
  return null;
}

const _androidFastfile = 'android/fastlane/Fastfile';

/// Fastfile'ın yorum satırları dışındaki satırları.
///
/// Kurallar yorumlara bakmamalı: şablon, tuzağı anlatırken tuzağın kendisini
/// (`beta`, `Dir.pwd`) yorumda anıyor.
List<String> _fastfileCodeLines(String content) => content
    .split('\n')
    .where((line) => !line.trimLeft().startsWith('#'))
    .toList();

/// Testçilere giden lane'in Play'de AÇIK teste yüklemesi.
///
/// zoddrun (2026-10-01): `deploy.sh android beta` paketi `track: "beta"` ile
/// yüklüyordu. Play'de `beta` AÇIK test kanalıdır — mağaza sayfasından herkes
/// katılabilir. Kişisel geliştirici hesabının "12 testçi, 14 gün" şartı ise
/// yalnızca KAPALI testi sayar; kapalı testin API kimliği `alpha`dır
/// (Play Console'da "Kapalı test - Alpha"). Paketler haftalarca yüklenip
/// sayaç hiç ilerlemiyordu.
///
/// Uyarı, engel değil: açık test bilinçli bir tercih olabilir. O durumda
/// Fastfile'a `# forge:acik-test` yazılır ve kural susar — üretim yayını
/// `--strict` ile çalıştığı için aksi hâlde her seferinde yayını durdururdu.
Finding? _androidFastlaneOpenTestingTrack(FlutterProject p) {
  final content = p.read(_androidFastfile);
  if (content == null) return null;
  if (content.contains('forge:acik-test')) return null;

  final beta = RegExp(r'''\btrack\s*(?::|=>)\s*["']beta["']''');
  if (!_fastfileCodeLines(content).any(beta.hasMatch)) return null;

  return const Finding(
    id: 'android-fastlane-open-testing-track',
    severity: Severity.warning,
    platform: Platform.android,
    title: 'Fastfile testçilere AÇIK test kanalına ("beta") yüklüyor',
    why: 'Google Play\'de "beta" kanalı açık testtir: mağaza sayfasından '
        'herkes katılabilir. Kişisel geliştirici hesabının üretime çıkmak '
        'için istediği "en az 12 testçi, 14 gün" şartı yalnızca KAPALI testi '
        'sayar; açık teste yüklenen sürümler bu sayacı hiç ilerletmez. Kapalı '
        'testin API kimliği "alpha"dır (Play Console\'da "Kapalı test - Alpha").',
    fix: '$_androidFastfile içinde testçi lane\'inin kanalını değiştirin:\n'
        '  upload_to_play_store(track: "alpha", ...)\n'
        'Açık test bilinçliyse Fastfile\'a şu yorumu ekleyin, uyarı susar:\n'
        '  # forge:acik-test',
  );
}

/// Fastfile'da çalışma dizinine (cwd) göre çözülen derleme çıktısı yolu.
///
/// fastlane lane gövdesini ve `before_all`'u android/fastlane/ içinde,
/// eylemleri (`upload_to_play_store`) ise android/ içinde çalıştırır. Aynı
/// "../build/..." eylem için Flutter kökündeki build/'e, Ruby kodu için
/// android/build/'e çıkar. zoddrun'da (2026-10-01) `before_all` içindeki
/// `File.expand_path(AAB_PATH, Dir.pwd)` denetimi bu yüzden her çalıştırmada
/// "App Bundle bulunamadı" ile düşüyordu. Çözüm yolu `__dir__`e (Fastfile'ın
/// kendi klasörü) göre mutlaklaştırmak.
///
/// Yalnızca derleme çıktısına bakar: `File.join(Dir.pwd, "release_notes.txt")`
/// gibi fastlane/ içindeki dosyalar lane gövdesinde doğru çözülür.
Finding? _androidFastlaneCwdRelativeBuildPath(FlutterProject p) {
  final content = p.read(_androidFastfile);
  if (content == null) return null;
  final lines = _fastfileCodeLines(content);

  // "../" ile başlayıp build/'e uzanan göreli yol taşıyan sabitler.
  final relativeBuild = RegExp(r'''["'](?:\.\./)+build/''');
  final constants = <String>{
    for (final line in lines)
      if (!line.contains('__dir__') && relativeBuild.hasMatch(line))
        ?RegExp(r'^\s*([A-Z][A-Z0-9_]*)\s*=').firstMatch(line)?.group(1),
  };

  // Yolu Ruby'nin kendisine (cwd'ye göre) çözdüren çağrılar.
  final fileOp = RegExp(
    r'Dir\.pwd|File\.(?:exist\?|file\?|expand_path|read|open|size)|Dir\.glob|Dir\[',
  );
  String? offending;
  for (final line in lines) {
    if (line.contains('__dir__') || !fileOp.hasMatch(line)) continue;
    final usesPath = relativeBuild.hasMatch(line) ||
        constants.any((c) => RegExp('\\b$c\\b').hasMatch(line));
    if (usesPath) {
      offending = line.trim();
      break;
    }
  }
  if (offending == null) return null;

  return Finding(
    id: 'android-fastlane-cwd-relative-path',
    severity: Severity.warning,
    platform: Platform.android,
    title: 'Fastfile derleme çıktısını çalışma dizinine göre arıyor',
    why: 'fastlane lane gövdesini ve before_all\'u android/fastlane/ içinde, '
        'eylemleri (upload_to_play_store) android/ içinde çalıştırır. Aynı '
        '"../build/..." yolu Ruby kodunda android/build\'e, eylemde Flutter '
        'kökündeki build\'e çıkar; "App Bundle bulunamadı" denetimi paket '
        'yerindeyken bile her çalıştırmada düşer.\n'
        '  $offending',
    fix: 'Yolu Fastfile\'ın kendi klasörüne göre mutlaklaştırın:\n'
        '  AAB_PATH = File.expand_path(\n'
        '    "../../build/app/outputs/bundle/release/app-release.aab", __dir__)\n'
        've File.exist?(AAB_PATH) ile doğrudan denetleyin.',
  );
}

// --------------------------------------------------------------------- iOS

Finding? _iosExportCompliance(FlutterProject p) {
  if (!p.hasIos) return null;
  final plist = p.iosInfoPlist;
  if (plist == null) return null;

  if (!plist.contains('ITSAppUsesNonExemptEncryption')) {
    return const Finding(
      id: 'ios-export-compliance',
      severity: Severity.warning,
      platform: Platform.ios,
      title: 'Info.plist içinde ITSAppUsesNonExemptEncryption yok',
      why: 'Bu anahtar olmadan App Store Connect HER yüklemede ihracat '
          'uyumluluğu sorusunu elle yanıtlamanızı bekler; otomatik yayın '
          'akışı orada durur.',
      fix: 'Uygulama standart HTTPS dışında şifreleme kullanmıyorsa '
          'ios/Runner/Info.plist içine ekleyin:\n'
          '  <key>ITSAppUsesNonExemptEncryption</key><false/>',
      autoFixable: true,
    );
  }
  return null;
}

Finding? _iosPrivacyManifest(FlutterProject p) {
  if (!p.hasIos) return null;
  if (p.exists('ios/Runner/PrivacyInfo.xcprivacy')) return null;

  return const Finding(
    id: 'ios-privacy-manifest',
    severity: Severity.warning,
    platform: Platform.ios,
    title: 'ios/Runner/PrivacyInfo.xcprivacy yok',
    why: 'Apple, gerekçe gerektiren API kullanan uygulamalarda gizlilik '
        'manifestini zorunlu tutuyor (UserDefaults, dosya zaman damgası, '
        'disk alanı bunlara dahil). Eksikse önce uyarı, sonra red gelir.',
    fix: 'PrivacyInfo.xcprivacy oluşturup topladığınız veri türlerini ve '
        'kullandığınız API gerekçelerini beyan edin. İçerik App Store '
        'Connect gizlilik anketiyle TUTARLI olmalıdır.',
  );
}

Finding? _iosPrivacyManifestRegistered(FlutterProject p) {
  if (!p.hasIos) return null;
  if (!p.exists('ios/Runner/PrivacyInfo.xcprivacy')) return null;

  if (!p.contains('ios/Runner.xcodeproj/project.pbxproj', 'PrivacyInfo.xcprivacy')) {
    return const Finding(
      id: 'ios-privacy-manifest-unregistered',
      severity: Severity.blocker,
      platform: Platform.ios,
      title: 'PrivacyInfo.xcprivacy var ama Xcode projesine kayıtlı değil',
      why: 'Dosya diskte duruyor ama uygulama paketine kopyalanmıyor. '
          'Apple onu göremez; dosyayı eklemiş olmanız hiçbir işe yaramaz. '
          'Sessizce başarısız olan bir durumdur.',
      fix: 'Xcode\'da dosyayı Runner hedefine sürükleyin ya da '
          'project.pbxproj içinde Copy Bundle Resources fazına ekleyin.',
    );
  }
  return null;
}

Finding? _iosPermissionStrings(FlutterProject p) {
  if (!p.hasIos) return null;
  final plist = p.iosInfoPlist;
  final pubspec = p.pubspec;
  if (plist == null || pubspec == null) return null;

  // Paket → gerekli Info.plist anahtarı
  const requirements = {
    'image_picker': ['NSCameraUsageDescription', 'NSPhotoLibraryUsageDescription'],
    'geolocator': ['NSLocationWhenInUseUsageDescription'],
    'record': ['NSMicrophoneUsageDescription'],
    'contacts_service': ['NSContactsUsageDescription'],
  };

  final missing = <String>[];
  requirements.forEach((package, keys) {
    if (!pubspec.contains('$package:')) return;
    for (final key in keys) {
      if (!plist.contains(key)) missing.add(key);
    }
  });

  if (missing.isEmpty) return null;
  return Finding(
    id: 'ios-permission-strings',
    severity: Severity.blocker,
    platform: Platform.ios,
    title: 'Info.plist içinde eksik izin açıklaması: ${missing.join(", ")}',
    why: 'iOS, açıklaması olmayan bir izni isteyen uygulamayı ÇALIŞMA ANINDA '
        'çökertir ve App Store incelemesi bunu reddeder.',
    fix: 'Her anahtar için kullanıcıya iznin neden gerektiğini anlatan bir '
        'metin ekleyin.',
  );
}

Finding? _iosSigningTeam(FlutterProject p) {
  if (!p.hasIos) return null;
  final pbxproj = p.read('ios/Runner.xcodeproj/project.pbxproj');
  if (pbxproj == null) return null;

  if (pbxproj.contains('DEVELOPMENT_TEAM')) return null;

  return const Finding(
    id: 'ios-no-development-team',
    severity: Severity.blocker,
    platform: Platform.ios,
    title: 'Xcode projesinde imzalama takımı (DEVELOPMENT_TEAM) tanımlı değil',
    why: 'Takım seçilmeden provisioning profile üretilemez, dolayısıyla arşiv '
        'de alınamaz. Xcode arayüzünde sarı bir uyarı olarak görünür ve '
        'kolayca gözden kaçar; yayın betiği ise anlaşılması güç bir imzalama '
        'hatasıyla durur.',
    fix: 'Xcode\'da Runner hedefi → Signing & Capabilities → Team seçin. '
        'Takım listesi boşsa Apple Developer Program üyeliğinizin etkin ve '
        'güncel sözleşmelerin kabul edilmiş olduğunu doğrulayın '
        '(developer.apple.com/terms).',
  );
}

Finding? _iosIpadOrientations(FlutterProject p) {
  if (!p.hasIos) return null;
  final plist = p.iosInfoPlist;
  if (plist == null) return null;

  // iPad hedeflenmiyorsa kural geçerli değil.
  final pbxproj = p.read('ios/Runner.xcodeproj/project.pbxproj') ?? '';
  if (!pbxproj.contains('TARGETED_DEVICE_FAMILY = "1,2"')) return null;

  // ~ipad dizisi dört yönü de içeriyorsa çoklu görev şartı zaten sağlanıyor.
  final ipadBlock = RegExp(
    r'UISupportedInterfaceOrientations~ipad</key>\s*<array>(.*?)</array>',
    dotAll: true,
  ).firstMatch(plist)?.group(1);
  if (ipadBlock == null) return null;

  final hasLandscape = ipadBlock.contains('LandscapeLeft') &&
      ipadBlock.contains('LandscapeRight');
  if (hasLandscape) return null;

  // Yatay yön beyan edilmemişse çoklu görev kapatılmış olmalı.
  if (plist.contains('UIRequiresFullScreen')) return null;

  return const Finding(
    id: 'ios-ipad-orientation-mismatch',
    severity: Severity.blocker,
    platform: Platform.ios,
    title: 'iPad yön beyanı eksik ve UIRequiresFullScreen yok',
    why: 'Uygulama iPad\'i hedefliyor ama iPad için yatay yönleri beyan '
        'etmiyor. iPad\'de çoklu görev (Split View) destekleyen uygulamalar '
        'dört yönü de beyan etmek zorundadır. App Store Connect yüklemeyi '
        '90474 hatasıyla REDDEDER — ve bunu ancak derleme, imzalama ve '
        'yükleme turunu tamamen harcadıktan sonra öğrenirsiniz.',
    fix: 'Uygulamanın yatay düzeni yoksa Info.plist içine ekleyin:\n'
        '  <key>UIRequiresFullScreen</key><true/>\n'
        'Yatay düzeni destekleyecekseniz onun yerine ~ipad dizisine '
        'LandscapeLeft ve LandscapeRight ekleyin. Üçüncü seçenek: iPad\'i '
        'hedeflemeyi bırakmak (TARGETED_DEVICE_FAMILY = "1").',
  );
}

// ----------------------------------------------------------------- reklam

/// Google'ın örnek yayıncı kimliği. Bütün test kimlikleri bunu içerir.
///
/// Yayına test kimliğiyle çıkmak sessiz bir hatadır: uygulama sorunsuz
/// çalışır, reklamlar görünür, hiçbir hata mesajı yoktur — yalnızca gelir
/// sıfırdır ve bu ancak haftalar sonra fark edilir.
const _admobTestPublisher = 'ca-app-pub-3940256099942544';

/// Reklam SDK'sı uygulama kimliğini yerel yapılandırmadan okur; yoksa
/// açılışta çöker.
Finding? _admobAppIdMissing(FlutterProject p) {
  if (!p.usesAds) return null;

  final missing = <String>[];
  if (p.hasIos && !(p.iosInfoPlist ?? '').contains('GADApplicationIdentifier')) {
    missing.add('ios/Runner/Info.plist → GADApplicationIdentifier');
  }
  if (p.hasAndroid &&
      !(p.androidManifest ?? '').contains('com.google.android.gms.ads.APPLICATION_ID')) {
    missing.add('AndroidManifest.xml → com.google.android.gms.ads.APPLICATION_ID');
  }
  if (missing.isEmpty) return null;

  return Finding(
    id: 'admob-app-id-missing',
    severity: Severity.blocker,
    platform: Platform.both,
    title: 'AdMob uygulama kimliği tanımlı değil: ${missing.join(", ")}',
    why: 'google_mobile_ads paketi kurulu ama uygulama kimliği yok. Reklam '
        'SDK\'sı bu durumda başlatılırken uygulamayı ÇÖKERTİR — reklam '
        'gösterilmemesiyle kalmaz, uygulama hiç açılmaz.',
    fix: 'AdMob konsolundan uygulamanın kimliğini (tilde\'li olan, '
        'ca-app-pub-XXX~YYY) alıp ilgili dosyaya yazın. Reklam BİRİMİ '
        'kimliği (bölü işaretli) buraya yazılmaz; o koda --dart-define ile '
        'geçer.',
  );
}

Finding? _admobTestApplicationId(FlutterProject p) {
  if (!p.usesAds) return null;

  final platforms = <String>[];
  if ((p.iosInfoPlist ?? '').contains(_admobTestPublisher)) platforms.add('iOS');
  if ((p.androidManifest ?? '').contains(_admobTestPublisher)) {
    platforms.add('Android');
  }
  if (platforms.isEmpty) return null;

  return Finding(
    id: 'admob-test-app-id',
    severity: Severity.warning,
    platform: platforms.length == 2
        ? Platform.both
        : (platforms.first == 'iOS' ? Platform.ios : Platform.android),
    title: 'AdMob TEST uygulama kimliği kullanılıyor: ${platforms.join(" ve ")}',
    why: 'Bu kimlikle yayınlanan uygulama kusursuz çalışır, reklamlar '
        'görünür ve hiçbir hata mesajı vermez — ama HİÇ gelir getirmez. '
        'Geri bildirim vermeyen bir hata olduğu için aylarca fark '
        'edilmeyebilir. Tek platformun unutulması da aynı şeydir.',
    fix: 'AdMob konsolundaki gerçek uygulama kimliğiyle değiştirin '
        '(ios/Runner/Info.plist ve android/app/src/main/AndroidManifest.xml). '
        'Geliştirme sırasında test reklamı görmeye devam edersiniz: reklam '
        'BİRİMİ kimlikleri ayrıdır ve yalnızca yayın derlemesinde '
        '--dart-define ile verilir.',
  );
}

Finding? _admobConsentMissing(FlutterProject p) {
  if (!p.usesAds) return null;
  if (p.libContains('ConsentInformation')) return null;

  return const Finding(
    id: 'admob-consent-missing',
    severity: Severity.warning,
    platform: Platform.both,
    title: 'Reklam onayı (UMP) hiç istenmiyor',
    why: 'AB ve İngiltere\'deki kullanıcılara onay formu göstermek '
        'zorunludur. Form gösterilmeyince bu bölgelerde reklam sunulmaz — '
        'yani hem gelir kaybı hem de Google yayıncı politikasının ihlali. '
        'Kod tarafı sessizce çalışmaya devam ettiği için fark edilmez.',
    fix: 'AdService.init() içinde ConsentInformation.requestConsentInfoUpdate '
        've ConsentForm.loadAndShowConsentFormIfRequired çağrılarını '
        'yapın, sonra canRequestAds() sonucuna göre reklam isteyin. '
        'Ayrıca AdMob konsolunda Privacy & messaging → GDPR mesajını '
        'yayınlamayı unutmayın: kod doğru olsa bile mesaj tanımlı değilse '
        'form çıkmaz.',
  );
}

Finding? _iosSkAdNetwork(FlutterProject p) {
  if (!p.usesAds || !p.hasIos) return null;
  final plist = p.iosInfoPlist;
  if (plist == null || plist.contains('SKAdNetworkItems')) return null;

  return const Finding(
    id: 'ios-skadnetwork-missing',
    severity: Severity.warning,
    platform: Platform.ios,
    title: 'Info.plist içinde SKAdNetworkItems yok',
    why: 'Reklam ağları bu liste olmadan uygulamanızdan gelen yüklemeleri '
        'ilişkilendiremez. Reklamlar görünmeye devam eder ama eCPM düşer; '
        'hiçbir hata mesajı almazsınız, yalnızca daha az kazanırsınız.',
    fix: 'ios/Runner/Info.plist içine SKAdNetworkItems dizisini ekleyin. '
        'Google\'ın kimliği cstr6suwn9.skadnetwork; aracılık (mediation) '
        'kullanıyorsanız tam listeyi Google\'ın SKAdNetwork belgesinden '
        'kopyalayın.',
  );
}

Finding? _iosTrackingUsageDescription(FlutterProject p) {
  if (!p.hasIos) return null;
  final pubspec = p.pubspec ?? '';
  if (!pubspec.contains('app_tracking_transparency:')) return null;
  if ((p.iosInfoPlist ?? '').contains('NSUserTrackingUsageDescription')) {
    return null;
  }

  return const Finding(
    id: 'ios-tracking-usage-description',
    severity: Severity.blocker,
    platform: Platform.ios,
    title: 'NSUserTrackingUsageDescription eksik',
    why: 'İzleme izni isteyen ama açıklama metni olmayan uygulama iOS '
        'tarafından çalışma anında ÇÖKERTİLİR ve App Store incelemesi '
        'reddeder.',
    fix: 'ios/Runner/Info.plist içine kullanıcıya iznin ne işe yaradığını '
        'anlatan bir metin ekleyin:\n'
        '  <key>NSUserTrackingUsageDescription</key>\n'
        '  <string>Reklamları ilgi alanlarınıza göre göstermek için.</string>',
  );
}

/// Reklam var, UMP onay formu gösteriliyor, ama Apple'ın izin diyaloğu
/// hiç açılmıyor.
///
/// Bu kural gerçek bir redden doğdu (Hazem The Frog 1.0, 2026-08-12):
/// Apple, Google'ın UMP formunu "izleme izni isteyen özel ekran" sayıp
/// **5.1.2(i)** ile reddetti. Kodda görünür bir hata yoktu; eksik olan tek
/// şey Apple'ın kendi diyaloğuydu.
Finding? _iosAttNeverRequested(FlutterProject p) {
  if (!p.usesAds || !p.hasIos) return null;
  // Onay formunu hiç göstermeyen proje ayrı bir kuralın konusu.
  if (!p.libContains('ConsentInformation')) return null;
  // Paket zaten eklenmişse sorun "çağrı yok" demektir; onu tek ve daha
  // net bir bulguyla söylemek için sahayı _iosAttPackageUnused'a bırakıyoruz.
  if (p.usesAtt) return null;

  return const Finding(
    id: 'ios-att-never-requested',
    severity: Severity.blocker,
    platform: Platform.ios,
    title: 'UMP onay formu gösteriliyor ama ATT izni hiç istenmiyor',
    why: 'iOS\'ta reklam kimliğine (IDFA) erişmek için Apple\'ın KENDİ izin '
        'diyaloğu şarttır; Google\'ın UMP formu onun yerine geçmez. Yalnızca '
        'UMP formunu gösteren uygulama, Apple\'ın gözünde "izleme izni '
        'isteyen özel ekran" gösteriyordur ve 5.1.2(i) ile reddedilir — '
        'gerçekten yaşandı. AdMob konsolunda ATT mesajı yayındaysa kullanıcı '
        'yalnızca Google\'ın ekranını görür, gerçek izin hiç sorulmaz.',
    fix: 'app_tracking_transparency paketini ekleyin, Info.plist\'e '
        'NSUserTrackingUsageDescription yazın ve AdService.init() içinde '
        'ŞU SIRAYLA ilerleyin:\n'
        '  UMP onayı → AppTrackingTransparency.requestTrackingAuthorization()'
        ' → MobileAds.initialize()\n'
        'İzin istemeyecekseniz AdMob konsolundaki ATT mesajını yayından '
        'kaldırın ve NSPrivacyTracking değerini false bırakın; arada kalmak '
        'reddedilir. Ayrıntı: docs/REKLAM.md',
  );
}

/// Paket bağımlılıklarda duruyor ama çağrı hiç yapılmıyor.
///
/// Paketi eklemek uygulamaya izin diyaloğu KAZANDIRMAZ. Bu ayrımı görmeden
/// "ATT eklendi" sanıp yeniden gönderilen sürüm aynı gerekçeyle geri döner.
Finding? _iosAttPackageUnused(FlutterProject p) {
  if (!p.hasIos || !p.usesAtt) return null;
  if (p.requestsTrackingAuthorization) return null;

  return const Finding(
    id: 'ios-att-package-unused',
    severity: Severity.blocker,
    platform: Platform.ios,
    title: 'app_tracking_transparency eklenmiş ama izin hiç istenmiyor',
    why: 'Paketin pubspec\'te olması izin diyaloğunu göstermez. Uygulama '
        'izin istemeden reklam kimliğini okuyamaz; App Store incelemesi de '
        '"izin istenmiyor" diyerek reddeder.',
    fix: 'Reklam SDK\'sı başlatılmadan ÖNCE çağırın:\n'
        '  await AppTrackingTransparency.requestTrackingAuthorization();\n'
        'Diyalog yalnızca uygulama ETKİN (resumed) durumdayken çıkar: '
        'açılışta, ilk kare çizilmeden istenen izin diyalog hiç görünmeden '
        'geri döner ve bir daha sorulamaz.',
  );
}

Finding? _privacyManifestIgnoresAds(FlutterProject p) {
  if (!p.usesAds || !p.hasIos) return null;
  final manifest = p.read('ios/Runner/PrivacyInfo.xcprivacy');
  if (manifest == null) return null; // ayrı kural zaten uyarıyor
  if (manifest.contains('ThirdPartyAdvertising') ||
      manifest.contains('NSPrivacyCollectedDataTypeDeviceID')) {
    return null;
  }

  return const Finding(
    id: 'privacy-manifest-ignores-ads',
    severity: Severity.warning,
    platform: Platform.ios,
    title: 'Gizlilik manifesti reklam verisinden hiç söz etmiyor',
    why: 'Uygulama reklam gösteriyor ama PrivacyInfo.xcprivacy yalnızca '
        'uygulamanın kendi verisini beyan ediyor. Asıl risk şurada: App '
        'Store Connect gizlilik anketi de aynı eksik hikâyeyi anlatıyorsa '
        'beyan gerçekle uyuşmaz ve bu bir red sebebidir.',
    fix: 'Manifeste reklam SDK\'sının topladığı türleri ekleyin '
        '(NSPrivacyCollectedDataTypeDeviceID ve '
        'NSPrivacyCollectedDataTypeAdvertisingData, amaç '
        'ThirdPartyAdvertising) ve App Store Connect gizlilik anketini '
        'AYNI biçimde doldurun: Tanımlayıcılar → Cihaz Kimliği, '
        'Kullanım Verisi → Reklam Verisi.',
  );
}

/// `NSPrivacyTracking` true ama izleme alan adı listesi boş.
///
/// Apple bu ikisini bir arada kabul etmez; yükleme aşamasında reddeder ve
/// sürüm "Invalid Binary" durumuna düşer:
///
///   ITMS-91064: Invalid tracking information — NSPrivacyTracking must be
///   true if NSPrivacyTrackingDomains isn't empty.
///
/// Bunu ancak derleme, imzalama ve yükleme turunu tamamen harcadıktan SONRA,
/// üstelik e-postayla öğrenirsiniz. Gerçekten yaşandı; bir build turu buna
/// gitti.
///
/// Diziyi doldurmak da çözüm değildir: iOS, ATT izni verilmemiş kullanıcıda
/// burada yazan alan adlarına giden istekleri ENGELLER. Google'ın reklam
/// alan adlarını yazan uygulama, izin vermeyen kullanıcıda reklamları
/// kişiselleştirilmemiş olarak değil HİÇ gösteremez. Doğrusu bu anahtarı
/// false bırakmak; izleme beyanı App Store Connect anketi ve ATT diyaloğu
/// ile yapılır.
Finding? _privacyManifestTrackingDomains(FlutterProject p) {
  if (!p.hasIos) return null;
  if (p.iosPrivacyManifestTracking != true) return null;
  if (!p.iosPrivacyTrackingDomainsEmpty) return null;

  return const Finding(
    id: 'privacy-manifest-tracking-domains-empty',
    severity: Severity.blocker,
    platform: Platform.ios,
    title: 'NSPrivacyTracking true ama NSPrivacyTrackingDomains boş',
    why: 'Apple bu ikisini bir arada kabul etmez: yükleme sonrası işlemede '
        'ITMS-91064 ile reddeder ve sürüm "Invalid Binary" durumuna düşer. '
        'Hatayı ancak tam bir derleme ve yükleme turunu harcadıktan sonra, '
        'üstelik e-postayla öğrenirsiniz.',
    fix: 'NSPrivacyTracking değerini false yapın. İzleme beyanı bu dosyayla '
        'değil, App Store Connect gizlilik anketi ve ATT diyaloğuyla '
        'yapılır.\n'
        'Alan adı listesini DOLDURARAK düzeltmeye çalışmayın: iOS, ATT izni '
        'verilmemiş kullanıcıda o alan adlarına giden istekleri engeller — '
        'reklamlar kişiselleştirilmemiş olarak değil, hiç gelmez.',
  );
}

// ------------------------------------------------------------------- ortak

/// Korunması gereken bir sır dosyası türü.
class SecretKind {
  const SecretKind(this.probe, this.label, this.pattern);

  /// Git'e sorulacak yol. Dosyanın var olması GEREKMEZ — `git check-ignore`
  /// saf yol eşleştirmesi yapar.
  final String probe;

  /// Kullanıcıya gösterilen ad.
  final String label;

  /// .gitignore'a yazılacak desen.
  final String pattern;
}

/// Anahtar dosyaları çoğu zaman .gitignore yazıldıktan SONRA yerine konur.
/// Bu yüzden var olan dosyalara değil desenlere bakıyoruz: açık kapıyı,
/// içeri bir şey girmeden önce fark etmek gerek.
const List<SecretKind> secretKinds = [
  SecretKind('ios/fastlane/AuthKey_FORGEPROBE.p8',
      'App Store Connect API anahtarı (.p8)', '*.p8'),
  SecretKind('android/fastlane/play-store-credentials.json',
      'Google Play servis hesabı anahtarı', '**/fastlane/play-store-credentials.json'),
  SecretKind('.env', 'Ortam değişkenleri (.env)', '.env'),
  SecretKind('android/key.properties', 'Android imzalama parolaları', 'key.properties'),
  SecretKind('android/app/upload-keystore.jks', 'Android anahtar deposu', '*.jks'),
  SecretKind('android/app/upload.keystore', 'Android anahtar deposu (.keystore)',
      '*.keystore'),
];

/// Git tarafından yok sayılmayan sır türleri.
///
/// Proje bir git deposu içinde değilse ya da git kurulu değilse `null` —
/// denetim yapılamadı demektir, "sorun yok" demek değil.
List<SecretKind>? unprotectedSecrets(FlutterProject p) {
  final unprotected = <SecretKind>[];

  for (final kind in secretKinds) {
    final io.ProcessResult result;
    try {
      result = io.Process.runSync(
        'git',
        ['check-ignore', '-q', kind.probe],
        workingDirectory: p.root,
      );
    } on io.ProcessException {
      return null; // git kurulu değil.
    }
    // 0: yok sayılıyor, 1: sayılmıyor, 128: git deposu değil.
    if (result.exitCode == 128) return null;
    if (result.exitCode == 1) unprotected.add(kind);
  }

  return unprotected;
}

Finding? _secretsNotIgnored(FlutterProject p) {
  final unprotected = unprotectedSecrets(p);
  if (unprotected == null || unprotected.isEmpty) return null;

  final labels = unprotected.map((k) => k.label).toSet().join(', ');
  final patterns = unprotected.map((k) => '  ${k.pattern}').toSet().join('\n');

  return Finding(
    id: 'secrets-not-ignored',
    severity: Severity.blocker,
    platform: Platform.both,
    title: 'Sır dosyaları .gitignore ile korunmuyor: $labels',
    why: 'Bu dosyalar depoya girerse imzalama anahtarlarınız ve mağaza '
        'erişim bilgileriniz açığa çıkar. Depo özel olsa bile geri alınamaz: '
        'git geçmişinden silinse dahi anahtarların iptal edilip yeniden '
        'üretilmesi gerekir. Üstelik dosyalar çoğu zaman .gitignore '
        'yazıldıktan sonra yerine konduğu için açık, bir şey sızana kadar '
        'fark edilmez.',
    fix: '.gitignore dosyasına ekleyin:\n'
        '$patterns\n'
        'Doğrulamak için:  git check-ignore -v <dosya>',
    autoFixable: true,
  );
}


Finding? _bundleIdMatch(FlutterProject p) {
  final android = p.androidApplicationId;
  final ios = p.iosBundleId;
  if (android == null || ios == null) return null;
  if (ios.contains(r'$(')) return null; // değişkenle tanımlanmış
  if (android == ios) return null;

  return Finding(
    id: 'bundle-id-mismatch',
    severity: Severity.warning,
    platform: Platform.both,
    title: 'Paket kimlikleri farklı: Android "$android", iOS "$ios"',
    why: 'İki mağazada farklı kimlik kullanmak zorunda değilsiniz; farklı '
        'olması derin bağlantı, analitik ve yayın betiklerinde karışıklık '
        'yaratır.',
    fix: 'Bilinçli bir tercih değilse ikisini eşitleyin.',
  );
}

Finding? _defaultBundleId(FlutterProject p) {
  final id = p.androidApplicationId ?? p.iosBundleId;
  if (id == null) return null;
  if (!id.startsWith('com.example')) return null;

  return Finding(
    id: 'default-bundle-id',
    severity: Severity.blocker,
    platform: Platform.both,
    title: 'Paket kimliği hâlâ varsayılan: "$id"',
    why: 'Apple ve Google "com.example" ile başlayan kimliği kabul etmez.',
    fix: 'Kendi alan adınıza göre değiştirin (ör. com.sirketiniz.uygulama). '
        'Bu değer yayınlandıktan sonra DEĞİŞTİRİLEMEZ.',
  );
}

Finding? _launcherIcon(FlutterProject p) {
  if (!p.hasAndroid) return null;
  // Flutter'ın varsayılan ikonu bu dosyadır; değiştirilmediyse boyutu
  // şablonla aynı kalır. Basit ve yeterli gösterge: özel ikon üretimi
  // yapılandırılmış mı?
  final pubspec = p.pubspec ?? '';
  if (pubspec.contains('flutter_launcher_icons')) return null;

  return const Finding(
    id: 'default-launcher-icon',
    severity: Severity.warning,
    platform: Platform.both,
    title: 'Özel uygulama ikonu yapılandırılmamış',
    why: 'Varsayılan Flutter logosuyla yayınlanan uygulama App Store '
        'incelemesinde reddedilir ve Play Store\'da kurumsal görünmez.',
    fix: 'flutter_launcher_icons paketini ekleyip assets/icon/icon.png '
        'dosyanızdan tüm boyutları üretin.',
  );
}

/// İkon yapılandırması var ama kaynak görsel yok.
///
/// `flutter_launcher_icons` satırının pubspec'te bulunması ikonun ÜRETİLDİĞİ
/// anlamına gelmez. Yapılandırma hazır, görsel eksik olduğunda uygulama
/// varsayılan Flutter logosuyla yayınlanır ve inceleme reddedilir.
Finding? _launcherIconSource(FlutterProject p) {
  final pubspec = p.pubspec ?? '';
  if (!pubspec.contains('flutter_launcher_icons')) return null;

  final missing = <String>[];
  for (final match in RegExp(
    r'''^\s+(?:image_path|adaptive_icon_foreground|image):\s*"?([^"\n]+)"?\s*$''',
    multiLine: true,
  ).allMatches(pubspec)) {
    final path = match.group(1)!.trim();
    if (!p.exists(path)) missing.add(path);
  }
  if (missing.isEmpty) return null;

  return Finding(
    id: 'launcher-icon-source-missing',
    severity: Severity.warning,
    platform: Platform.both,
    title: 'İkon kaynak görseli yok: ${missing.toSet().join(", ")}',
    why: 'pubspec.yaml ikon üretimini yapılandırıyor ama kaynak görsel '
        'diskte yok; üretim hiç çalışmamış demektir. Uygulama varsayılan '
        'Flutter logosuyla yayınlanır — App Store bunu reddeder.',
    fix: '1024x1024, saydamlık İÇERMEYEN bir PNG koyup üretimi çalıştırın:\n'
        '  dart run flutter_launcher_icons\n'
        '  dart run flutter_native_splash:create',
  );
}

Finding? _appDescription(FlutterProject p) {
  final pubspec = p.pubspec ?? '';
  if (!pubspec.contains('A new Flutter project')) return null;

  return const Finding(
    id: 'default-description',
    severity: Severity.info,
    platform: Platform.both,
    title: 'pubspec.yaml açıklaması hâlâ şablon metni',
    why: 'Küçük bir ayrıntı ama projenin elden geçirilmediğinin işareti.',
    fix: 'description alanını uygulamanızı anlatan bir cümleyle değiştirin.',
    autoFixable: false,
  );
}

// -------------------------------------------------------- yazı tipi ve ses

/// Türkçe arayüzün ihtiyaç duyduğu, ASCII dışındaki harfler.
const _turkishLetters = 'ÇĞİÖŞÜçğıöşü';

/// pubspec.yaml'daki `flutter: fonts:` altında beyan edilen dosyalar,
/// aile adıyla birlikte.
List<({String family, String asset})> _declaredFonts(FlutterProject p) {
  final raw = p.pubspec;
  if (raw == null) return const [];
  try {
    final doc = loadYaml(raw);
    final fonts = (doc is YamlMap ? doc['flutter'] : null) is YamlMap ? doc['flutter']['fonts'] : null;
    if (fonts is! YamlList) return const [];
    return [
      for (final fam in fonts)
        if (fam is YamlMap && fam['fonts'] is YamlList)
          for (final f in fam['fonts'] as YamlList)
            if (f is YamlMap && f['asset'] is String) (family: '${fam['family']}', asset: f['asset'] as String),
    ];
  } on YamlException {
    return const [];
  }
}

/// Uygulamaya gömülen yazı tipinde Türkçe harfler eksik.
///
/// Harf Kulesi (2026-12-05): yuvarlak başlık yazı tipi olarak Fredoka
/// seçildi; Ğ, İ, Ş, ğ ve ş harfleri yoktu. Flutter eksik glifi sessizce
/// sistem yazı tipinden çizer — kelimenin ortasında bir harf başka yazı
/// tipiyle, başka kalınlıkta görünür. Hata vermez, ekran görüntüsünde
/// gözden kaçar; kelime oyununda doğrudan oynanışı bozar.
///
/// Yalnızca Türkçe arayüzlü uygulamada çalışır (`Locale('tr'`).
Finding? _bundledFontMissingTurkish(FlutterProject p) {
  if (!p.libContains("Locale('tr'") && !p.libContains('Locale("tr"')) return null;
  final problems = <String>[];
  for (final font in _declaredFonts(p)) {
    final file = io.File(p.path(font.asset));
    if (!file.existsSync()) continue; // eksik dosyayı Flutter derlemesi zaten söyler
    final missing = missingCodepoints(file.readAsBytesSync(), _turkishLetters.runes);
    if (missing == null || missing.isEmpty) continue;
    final letters = missing.map(String.fromCharCode).join(' ');
    problems.add('${font.family} (${font.asset}): $letters');
  }
  if (problems.isEmpty) return null;
  return Finding(
    id: 'font-missing-turkish-glyphs',
    severity: Severity.warning,
    platform: Platform.both,
    title: 'Gömülü yazı tipinde Türkçe harfler eksik — ${problems.join('; ')}',
    why: 'Flutter eksik harfi sessizce sistem yazı tipiyle çizer: kelimenin '
        'ortasındaki Ğ, İ ya da Ş başka yazı tipinde ve kalınlıkta görünür. '
        'Hata vermez, kolayca gözden kaçar ve uygulama özensiz görünür.',
    fix: 'Türkçe harfleri içeren bir yazı tipi seçin (ör. Baloo 2, Nunito, '
        'Inter) ve gömmeden önce denetleyin. fonttools ile alt küme '
        'alırken Latin Genişletilmiş-A aralığını (U+0100–017F) dahil edin.',
  );
}

/// `AudioContextConfig(...)` çağrılarının argüman metinleri (lib/ içinde).
Iterable<String> _audioContextConfigCalls(FlutterProject p) sync* {
  final dir = io.Directory(p.path('lib'));
  if (!dir.existsSync()) return;
  for (final entity in dir.listSync(recursive: true)) {
    if (entity is! io.File || !entity.path.endsWith('.dart')) continue;
    final src = entity.readAsStringSync();
    var from = 0;
    while (true) {
      final i = src.indexOf('AudioContextConfig(', from);
      if (i < 0) break;
      var depth = 0;
      var j = i + 'AudioContextConfig'.length;
      for (; j < src.length; j++) {
        if (src[j] == '(') depth++;
        if (src[j] == ')' && --depth == 0) break;
      }
      yield src.substring(i, j.clamp(i, src.length));
      from = j;
    }
  }
}

/// audioplayers'ın genel ses ayarı, iOS'ta kurulamayan bir birleşimle.
///
/// Harf Kulesi (2026-12-05): "sessiz anahtarına uy, kullanıcının müziğini
/// kesme" niyetiyle `AudioContextConfig(respectSilence: true, focus:
/// mixWithOthers)` yazıldı. Paket bu birleşimi iOS'ta assert ile reddediyor;
/// ses servisi hatayı yutup sessiz devam ettiği için oyun HİÇ ses çıkarmadan
/// çalıştı. Sürüm derlemesinde assert yok ama ayar yine yanlış: iOS'ta
/// `ambient` kategorisine o kategoriyle geçersiz `mixWithOthers` eklenir,
/// Android'de `respectSilence` sesleri ZİL SESİ kanalına yönlendirir.
Finding? _audioContextInvalidOnIos(FlutterProject p) {
  for (final call in _audioContextConfigCalls(p)) {
    final silence = RegExp(r'respectSilence\s*:\s*true').hasMatch(call);
    final conflict = call.contains('mixWithOthers') ||
        call.contains('duckOthers') ||
        call.contains('AudioContextConfigRoute.speaker');
    if (!silence || !conflict) continue;
    return const Finding(
      id: 'audio-context-invalid-ios',
      severity: Severity.warning,
      platform: Platform.both,
      title: 'AudioContextConfig: respectSilence, mixWithOthers/duckOthers/speaker ile birlikte',
      why: 'audioplayers bu birleşimi iOS\'ta assert ile reddeder; ses servisi '
          'hatayı yutuyorsa uygulama hiç ses çıkarmadan çalışır ve kimse fark '
          'etmez. Sürüm derlemesinde de ayar yanlıştır: Android\'de '
          'respectSilence sesleri zil sesi kanalına yönlendirir.',
      fix: 'Genel AudioContextConfig yerine bağlamı platform başına kurun:\n'
          '  AudioContext(\n'
          '    iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient),\n'
          '    android: AudioContextAndroid(usageType: AndroidUsageType.game,\n'
          '        contentType: AndroidContentType.sonification,\n'
          '        audioFocus: AndroidAudioFocus.none),\n'
          '  )\n'
          'iOS ambient hem sessiz anahtarına uyar hem de diğer seslerle karışır.',
    );
  }
  return null;
}
