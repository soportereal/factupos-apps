import 'package:factusuper/datos/actualizacion.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('compara versiones como números', () {
    expect(compararVersion('1.0.10', '1.0.9'), 1);
    expect(compararVersion('1.0.1', '1.0.1'), 0);
    expect(compararVersion('1.0.0', '1.0.1'), -1);
    expect(compararVersion('1.1', '1.0.9'), 1);
  });

  // #4154: Android compara contra SU APK del catálogo (versionCode), no contra el json de Windows.
  test('Android: solo hay versión nueva si el APK publicado trae versionCode mayor', () {
    final cat = {
      'apps': [
        {
          'paquete': 'com.factupos.factusuper',
          'versionCode': 27,
          'version': '1.10.3',
          'url': 'https://soportereal.com/software/factupos-app/android/FactuSuper-Android.apk',
        },
        {
          'paquete': 'com.factupos.factumovil',
          'versionCode': 26,
          'version': '1.10.2',
          'url': 'https://soportereal.com/software/factupos-app/android/FactuMovil-Android.apk',
        },
      ],
    };
    // el caso del reporte: tiene la 1.10.2 (26) y el APK publicado es la MISMA → no avisa
    expect(
      versionNuevaAndroid(cat, 'com.factupos.factumovil', 26, '1.10.2'),
      isNull,
    );
    final v = versionNuevaAndroid(cat, 'com.factupos.factusuper', 26, '1.10.2');
    expect(v?.nueva, '1.10.3');
    expect(v?.url, endsWith('FactuSuper-Android.apk'));
    expect(
      versionNuevaAndroid(cat, 'com.factupos.factusuper', 27, '1.10.3'),
      isNull,
    );
    expect(versionNuevaAndroid(cat, 'com.otra', 1, '1.0'), isNull);
    expect(
      versionNuevaAndroid(
        {'version': '9.9.9'},
        'com.factupos.factusuper',
        1,
        '1.0',
      ),
      isNull,
    );
  });
}
