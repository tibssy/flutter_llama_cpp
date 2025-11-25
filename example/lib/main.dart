import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:http/http.dart' as http;
import 'package:flutter_llama_cpp/flutter_llama_cpp.dart';

// ==========================================
// --- MODEL CONFIGURATION ---
// ==========================================

// --- OPTION A: TinyLlama (Current) ---
// const modelUrl =
//     'https://huggingface.co/TheBloke/TinyLlama-1.1B-Chat-v1.0-GGUF/resolve/main/tinyllama-1.1b-chat-v1.0.Q4_K_M.gguf?download=true';
// const modelFileName = 'tinyllama-1.1b-chat-v1.0.Q4_K_M.gguf';
// const stopToken = "</s>";

// // Format function for TinyLlama
// String formatPrompt(String system, String user) {
//   return "<|system|>\n$system</s>\n<|user|>\n$user</s>\n<|assistant|>";
// }

// --- OPTION B: Gemma (Uncomment to use) ---
const modelUrl =
    'https://huggingface.co/unsloth/gemma-3-1b-it-GGUF/resolve/main/gemma-3-1b-it-Q4_K_M.gguf?download=true';
const modelFileName = 'gemma-3-1b-it-Q4_K_M.gguf';
const stopToken = "<end_of_turn>";

String formatPrompt(String system, String user) {
  // Gemma puts system instructions inside the first user turn usually
  return "<start_of_turn>user\n$system\n\n$user<end_of_turn>\n<start_of_turn>model\n";
}

// ==========================================

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Native Llama',
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.indigo,
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.indigo,
        brightness: Brightness.dark,
      ),
      themeMode: ThemeMode.system,
      home: const ChatScreen(),
    );
  }
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _controller = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FlutterLlamaCpp _llama = FlutterLlamaCpp();

  String _status = "Initializing...";
  String _generatedText = "";
  bool _isModelLoaded = false;
  bool _isGenerating = false;
  double? _downloadProgress;

  @override
  void initState() {
    super.initState();
    // Start loading process immediately
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  Future<void> _bootstrap() async {
    final dir = await getApplicationDocumentsDirectory();
    final File modelFile = File('${dir.path}/$modelFileName');

    if (!await modelFile.exists()) {
      setState(() => _status = "Downloading Model...");
      await _downloadModel(modelUrl, modelFile);
    }

    setState(() => _status = "Loading Engine...");

    // Load the model into C++ memory
    final success = await _llama.loadModel(modelFile.path);

    if (success) {
      setState(() {
        _isModelLoaded = true;
        _status = "Ready";
      });
    } else {
      setState(() => _status = "Failed to load engine");
    }
  }

  Future<void> _downloadModel(String url, File file) async {
    try {
      final request = http.Request('GET', Uri.parse(url));
      final response = await http.Client().send(request);
      final contentLength = response.contentLength ?? 1;

      int received = 0;
      final sink = file.openWrite();

      await response.stream.listen((chunk) {
        sink.add(chunk);
        received += chunk.length;

        // Update progress UI
        setState(() {
          _downloadProgress = received / contentLength;
          _status =
              "Downloading: ${(received / 1024 / 1024).toStringAsFixed(0)} MB";
        });
      }).asFuture();

      await sink.close();
      setState(() => _downloadProgress = null);
    } catch (e) {
      setState(() => _status = "Download Failed: $e");
    }
  }

  void _sendMessage() {
    final text = _controller.text.trim();
    if (text.isEmpty || !_isModelLoaded || _isGenerating) return;

    _controller.clear();
    FocusScope.of(context).unfocus(); // Dismiss keyboard

    setState(() {
      _isGenerating = true;
      _generatedText =
          ""; // Clear previous (or append if you want a full chat history)
      _status = "Thinking...";
    });

    // 1. Format the Prompt
    final fullPrompt = formatPrompt(
      "You are a helpful, concise assistant.",
      text,
    );

    print("Sending to C++: $fullPrompt");

    // 2. Send to C++
    _llama
        .generate(fullPrompt, stopToken)
        .listen(
          (token) {
            setState(() {
              _generatedText += token;
            });
          },
          onDone: () {
            setState(() {
              _isGenerating = false;
              _status = "Ready";
            });
          },
          onError: (e) {
            setState(() {
              _status = "Error: $e";
              _isGenerating = false;
            });
          },
        );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Native Llama', style: TextStyle(fontSize: 18)),
            Text(
              _status,
              style: const TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ],
        ),
        actions: [
          if (_isGenerating)
            IconButton(
              icon: const Icon(Icons.stop_circle_outlined, color: Colors.red),
              onPressed: () {
                // Implementing cancel requires storing the Isolate capability,
                // For now, we just reset UI, C++ will finish eventually.
                setState(() => _isGenerating = false);
              },
            ),
        ],
      ),
      body: Column(
        children: [
          if (_downloadProgress != null)
            LinearProgressIndicator(value: _downloadProgress),

          // Output Area
          Expanded(
            child: Container(
              width: double.infinity,
              margin: const EdgeInsets.all(16),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(12),
              ),
              child: SingleChildScrollView(
                controller: _scrollController,
                child: Text(
                  _generatedText.isEmpty ? "Say hello!" : _generatedText,
                  style: const TextStyle(fontSize: 16, height: 1.5),
                ),
              ),
            ),
          ),

          // Input Area
          Padding(
            padding: const EdgeInsets.all(16.0),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    enabled: !_isGenerating && _isModelLoaded,
                    decoration: InputDecoration(
                      hintText: "Type a message...",
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(30),
                      ),
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 16,
                      ),
                    ),
                    onSubmitted: (_) => _sendMessage(),
                  ),
                ),
                const SizedBox(width: 12),
                FloatingActionButton(
                  onPressed: (_isGenerating || !_isModelLoaded)
                      ? null
                      : _sendMessage,
                  child: _isGenerating
                      ? const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(color: Colors.white),
                        )
                      : const Icon(Icons.arrow_upward),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
