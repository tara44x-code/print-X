// حذف الخلفية: محرك ONNX على الموبايل والحاسبة، وبديل فارغ على الويب.
export 'bg_ai_common.dart';
export 'bg_ai_native.dart' if (dart.library.js_interop) 'bg_ai_web.dart';
