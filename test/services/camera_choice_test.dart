import 'package:flutter_photobooth/services/camera/camera_service.dart';
import 'package:flutter_test/flutter_test.dart';

const facetime = CameraDevice(name: 'FaceTime HD Camera (Built-in)');
const sony = CameraDevice(name: 'Sony Camera (Imaging Edge)');
const obs = CameraDevice(name: 'OBS Virtual Camera');
const brio = CameraDevice(name: 'Logitech BRIO');

/// A sample device list.
const sampleMac = [facetime, sony, obs];

int pick(
  List<CameraDevice> devices, [
  CameraConfig config = const CameraConfig(),
]) => CameraChoice.pick(devices, config);

void main() {
  group('kindOf', () {
    test('built-in names', () {
      for (final n in [
        'FaceTime HD Camera (Built-in)',
        'Integrated Camera',
        'Internal Webcam',
        'Built-in Retina Camera',
      ]) {
        expect(CameraChoice.kindOf(n), CameraKind.builtIn, reason: n);
      }
    });

    test('ignored: Imaging Edge and virtual cameras', () {
      expect(
        CameraChoice.kindOf('Sony Camera (Imaging Edge)'),
        CameraKind.ignored,
      );
      expect(CameraChoice.kindOf('OBS Virtual Camera'), CameraKind.ignored);
      expect(
        CameraChoice.kindOf('OBS Virtual Camera', builtIn: false),
        CameraKind.ignored,
        reason: 'ignored names win over the platform flag',
      );
    });

    test('anything else is external; the platform flag wins over names', () {
      expect(CameraChoice.kindOf('Logitech BRIO'), CameraKind.external);
      expect(
        CameraChoice.kindOf('Logitech BRIO', builtIn: true),
        CameraKind.builtIn,
      );
      expect(
        CameraChoice.kindOf('FaceTime', builtIn: false),
        CameraKind.external,
      );
    });
  });

  group('pick', () {
    test("sample list: built-in chosen, driver and virtual ignored", () {
      expect(pick(sampleMac), 0);
    });

    test('a USB webcam is picked first', () {
      expect(pick([...sampleMac, brio]), 3);
      expect(pick([facetime, brio]), 1);
    });

    test('name override (case-insensitive), even for ignored devices', () {
      expect(pick([...sampleMac, brio], const CameraConfig(name: 'sony')), 1);
      expect(pick(sampleMac, const CameraConfig(name: '  OBS ')), 2);
    });

    test('unknown name → the automatic choice', () {
      expect(pick([...sampleMac, brio], const CameraConfig(name: 'Canon')), 3);
    });

    test('index (Python CAMERA_INDEX) beats the automatic choice', () {
      expect(pick([...sampleMac, brio], const CameraConfig(index: 1)), 1);
      expect(pick([...sampleMac, brio], const CameraConfig(index: 7)), 3);
    });

    test('name beats index', () {
      expect(pick(sampleMac, const CameraConfig(name: 'obs', index: 0)), 2);
    });

    test('only ignored devices → the first of them (last resort)', () {
      expect(pick([sony, obs]), 0);
      expect(pick([obs, sony]), 0);
    });

    test('facing fallback (iPad) when there is no external camera', () {
      const back = CameraDevice(
        name: 'Back Camera',
        builtIn: true,
        facing: CameraFacing.back,
      );
      const front = CameraDevice(
        name: 'Front Camera',
        builtIn: true,
        facing: CameraFacing.front,
      );
      const usbc = CameraDevice(name: 'USB-C Camera', builtIn: false);
      const ipad = CameraConfig(facing: CameraFacing.front);
      expect(pick([back, front], ipad), 1);
      expect(pick([back, front, usbc], ipad), 2, reason: 'external first');
      expect(pick([back, front]), 0, reason: 'no facing → first built-in');
    });

    test('no devices → CameraException', () {
      expect(() => pick(const []), throwsA(isA<CameraException>()));
    });
  });

  test('describe lists every device with its kind and the choice', () {
    expect(
      CameraChoice.describe(sampleMac, 0),
      'Camera: 0 FaceTime HD Camera (Built-in) [builtIn] · '
      '1 Sony Camera (Imaging Edge) [ignored] · '
      '2 OBS Virtual Camera [ignored] → using 0 FaceTime HD Camera (Built-in)',
    );
  });
}
