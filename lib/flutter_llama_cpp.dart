import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'package:ffi/ffi.dart';

// --- C Type Definitions ---
typedef LoadModelC = Int32 Function(Pointer<Utf8> path);
typedef LoadModelDart = int Function(Pointer<Utf8> path);

typedef TokenCallbackC = Void Function(Pointer<Utf8> text);

typedef GenerateTextC =
    Void Function(
      Pointer<Utf8> prompt,
      Pointer<Utf8> stop,
      Pointer<NativeFunction<TokenCallbackC>> callback,
    );
typedef GenerateTextDart =
    void Function(
      Pointer<Utf8> prompt,
      Pointer<Utf8> stop,
      Pointer<NativeFunction<TokenCallbackC>> callback,
    );

// --- BACKGROUND ISOLATE ENTRY POINT ---
// This function runs in the new thread.
void _isolateEntry(List<dynamic> args) {
  final String prompt = args[0];
  final String stopWord = args[1];
  final int callbackAddr = args[2];
  final SendPort exitPort = args[3]; // To signal we are done

  // 1. Load Library (Must be re-opened in the new thread)
  final lib = Platform.isAndroid
      ? DynamicLibrary.open('libnative_llama.so')
      : DynamicLibrary.process();

  final generateFunc = lib.lookupFunction<GenerateTextC, GenerateTextDart>(
    'generate_text',
  );

  // 2. Prepare C Pointers
  final cPrompt = prompt.toNativeUtf8();
  final cStop = stopWord.toNativeUtf8();

  // 3. Reconstruct the callback pointer
  final cCallback = Pointer<NativeFunction<TokenCallbackC>>.fromAddress(
    callbackAddr,
  );

  try {
    // 4. Run the C++ Loop (Blocking)
    generateFunc(cPrompt, cStop, cCallback);
  } finally {
    malloc.free(cPrompt);
    malloc.free(cStop);
    // Tell the main thread we are finished
    exitPort.send("DONE");
  }
}

class FlutterLlamaCpp {
  late DynamicLibrary _lib;
  late LoadModelDart _loadModel;

  FlutterLlamaCpp() {
    if (Platform.isAndroid) {
      _lib = DynamicLibrary.open('libnative_llama.so');
    } else if (Platform.isIOS) {
      _lib = DynamicLibrary.process();
    } else {
      throw UnsupportedError("Only Android/iOS supported for now");
    }
    _loadModel = _lib.lookupFunction<LoadModelC, LoadModelDart>('load_model');
  }

  Future<bool> loadModel(String modelPath) async {
    final cPath = modelPath.toNativeUtf8();
    final result = _loadModel(cPath);
    malloc.free(cPath);
    return result == 0;
  }

  Stream<String> generate(String prompt, String stopWord) {
    final controller = StreamController<String>();
    final ReceivePort exitPort =
        ReceivePort(); // Listen for when isolate is done

    // 1. Create the C-callable listener on the MAIN thread
    final callback = NativeCallable<TokenCallbackC>.listener((
      Pointer<Utf8> text,
    ) {
      final token = text.toDartString();
      controller.add(token);
    });

    // 2. Spawn the background thread
    // We pass ONLY primitives: Strings, Int, and one SendPort.
    Isolate.spawn(_isolateEntry, [
      prompt,
      stopWord,
      callback.nativeFunction.address,
      exitPort.sendPort,
    ]);

    // 3. Listen for completion
    exitPort.listen((message) {
      if (message == "DONE") {
        controller.close();
        callback.close();
        exitPort.close();
      }
    });

    return controller.stream;
  }
}
