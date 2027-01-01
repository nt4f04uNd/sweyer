import 'package:sweyer/app.dart';
import 'package:sweyer/services/firebase.dart';

Future<void> main() => runSweyer(initializeServices: initializeFirebaseServices);
