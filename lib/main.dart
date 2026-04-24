import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart'; // ✅ Added

import 'auth_page.dart';
import 'saved_texts_page.dart';
import 'firebase_options.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // ✅ Load .env file first
  await dotenv.load(fileName: ".env");

  // ── SQLite FFI setup for desktop platforms ─────────────────────────────────
  if (!kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.windows ||
          defaultTargetPlatform == TargetPlatform.linux ||
          defaultTargetPlatform == TargetPlatform.macOS)) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }

  // ── Firebase initialization ────────────────────────────────────────────────
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'EduKwiz',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.deepPurple),
        useMaterial3: true,
      ),
      home: const AuthPage(),
    );
  }
}

// ─── Data Model ───────────────────────────────────────────────────────────────

class QuizQuestion {
  final String       question;
  final List<String> choices;
  final int          correctIndex;
  final String       explanation;

  QuizQuestion({
    required this.question,
    required this.choices,
    required this.correctIndex,
    required this.explanation,
  });

  factory QuizQuestion.fromJson(Map<String, dynamic> json) {
    return QuizQuestion(
      question:     json['question']      as String,
      choices:      List<String>.from(json['choices']),
      correctIndex: json['correct_index'] as int,
      explanation:  json['explanation']   as String,
    );
  }

  Map<String, dynamic> toJson() => {
        'question':      question,
        'choices':       choices,
        'correct_index': correctIndex,
        'explanation':   explanation,
      };
}

// ─── Quiz Generator Page ──────────────────────────────────────────────────────

class QuizGeneratorPage extends StatefulWidget {
  final String userId;
  final String username;

  const QuizGeneratorPage({
    super.key,
    required this.userId,
    required this.username,
  });

  @override
  State<QuizGeneratorPage> createState() => _QuizGeneratorPageState();
}

class _QuizGeneratorPageState extends State<QuizGeneratorPage> {
  final TextEditingController _textController = TextEditingController();
  bool   _isLoading    = false;
  String _errorMessage = '';

  // ✅ Load API key from .env instead of hardcoding
  final String _apiKey = dotenv.env['GROQ_API_KEY']!;

  // ── Save to Firestore IN BACKGROUND (non-blocking) ────────────
  void _saveToFirestoreBackground(
      String inputText, List<QuizQuestion> questions) {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;

    final title = inputText.length > 60
        ? '${inputText.substring(0, 60)}...'
        : inputText;

    // No await — fires and forgets so UI is never blocked
    FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('history')
        .add({
      'title':     title,
      'content':   inputText,
      'questions': questions.map((q) => q.toJson()).toList(),
      'saved_at':  DateTime.now().toUtc().toIso8601String(),
    }).catchError((e) => debugPrint('Firestore save error: $e'));
  }

  Future<void> _generateQuiz() async {
    final inputText = _textController.text.trim();
    if (inputText.isEmpty) {
      setState(() => _errorMessage = 'Please paste some text first.');
      return;
    }

    setState(() {
      _isLoading    = true;
      _errorMessage = '';
    });

    const systemPrompt = '''
You are a quiz generator. Given a text, generate exactly 5 multiple-choice quiz questions based on it.

Respond ONLY with a valid JSON array. No markdown, no explanation, no code fences.

Format:
[
  {
    "question": "...",
    "choices": ["A. ...", "B. ...", "C. ...", "D. ..."],
    "correct_index": 0,
    "explanation": "..."
  }
]

Rules:
- correct_index is 0-based (0 = A, 1 = B, 2 = C, 3 = D)
- Each question must have exactly 4 choices
- Base all questions strictly on the provided text
''';

    try {
      final response = await http.post(
        Uri.parse('https://api.groq.com/openai/v1/chat/completions'),
        headers: {
          'Content-Type':  'application/json',
          'Authorization': 'Bearer $_apiKey',
        },
        body: jsonEncode({
          'model': 'llama-3.1-8b-instant',
          'messages': [
            {'role': 'system', 'content': systemPrompt},
            {
              'role':    'user',
              'content': 'Generate a quiz from this text:\n\n$inputText',
            },
          ],
          'temperature': 0.5,
        }),
      );

      if (response.statusCode == 200) {
        final data    = jsonDecode(response.body);
        final content =
            data['choices'][0]['message']['content'] as String;

        final cleaned = content
            .replaceAll(RegExp(r'```json\s*'), '')
            .replaceAll(RegExp(r'```\s*'), '')
            .trim();

        final List<dynamic> jsonList = jsonDecode(cleaned);
        final questions =
            jsonList.map((e) => QuizQuestion.fromJson(e)).toList();

        // ✅ Save in background — does NOT block navigation
        _saveToFirestoreBackground(inputText, questions);

        if (!mounted) return;

        // ✅ Navigate immediately — quiz loads at full speed
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => QuizPage(questions: questions),
          ),
        );
      } else {
        setState(() => _errorMessage =
            'API Error ${response.statusCode}: ${response.body}');
      }
    } catch (e) {
      setState(() => _errorMessage = 'Error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  // ── Sign out ──────────────────────────────────────────────────
  Future<void> _signOut() async {
    await FirebaseAuth.instance.signOut();
    if (!mounted) return;
    Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => const AuthPage()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F3FF),
      appBar: AppBar(
        backgroundColor: Colors.deepPurple,
        foregroundColor: Colors.white,
        title: const Text(
          'AI Quiz Generator',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            icon:    const Icon(Icons.history_rounded),
            tooltip: 'History',
            onPressed: () async {
              final selected = await Navigator.push<String>(
                context,
                MaterialPageRoute(
                  builder: (_) =>
                      SavedTextsPage(userId: widget.userId),
                ),
              );
              if (selected != null) {
                _textController.text = selected;
              }
            },
          ),
          IconButton(
            icon:    const Icon(Icons.logout_rounded),
            tooltip: 'Log Out',
            onPressed: _signOut,
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Welcome card ──────────────────────────────────────────
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color:      Colors.deepPurple.withOpacity(0.08),
                    blurRadius: 12,
                  ),
                ],
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color:        Colors.deepPurple.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(Icons.quiz_rounded,
                        color: Colors.deepPurple, size: 28),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Hello, ${widget.username}! 👋',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize:   15),
                        ),
                        const SizedBox(height: 2),
                        const Text(
                          'The AI will generate 5 quiz questions for you.',
                          style: TextStyle(
                              color: Colors.grey, fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),

            const SizedBox(height: 20),

            // ── Text input ────────────────────────────────────────────
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color:      Colors.deepPurple.withOpacity(0.06),
                      blurRadius: 10,
                    ),
                  ],
                ),
                child: TextField(
                  controller:        _textController,
                  maxLines:          null,
                  expands:           true,
                  textAlignVertical: TextAlignVertical.top,
                  style: const TextStyle(fontSize: 15, height: 1.6),
                  decoration: InputDecoration(
                    hintText:
                        'Paste your article, notes, or any text here...',
                    hintStyle:
                        TextStyle(color: Colors.grey.shade400),
                    contentPadding: const EdgeInsets.all(16),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(
                          color: Colors.deepPurple.shade100),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide(
                          color: Colors.deepPurple.shade100),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: const BorderSide(
                          color: Colors.deepPurple, width: 2),
                    ),
                  ),
                ),
              ),
            ),

            const SizedBox(height: 16),

            // ── Error message ─────────────────────────────────────────
            if (_errorMessage.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  _errorMessage,
                  style: const TextStyle(
                      color: Colors.red, fontSize: 13),
                ),
              ),

            // ── Generate button ───────────────────────────────────────
            SizedBox(
              height: 54,
              child: ElevatedButton.icon(
                onPressed: _isLoading ? null : _generateQuiz,
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.deepPurple,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14)),
                  elevation: 2,
                ),
                icon: _isLoading
                    ? const SizedBox(
                        width:  20,
                        height: 20,
                        child:  CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2),
                      )
                    : const Icon(Icons.auto_awesome_rounded),
                label: Text(
                  _isLoading ? 'Generating Quiz...' : 'Generate Quiz',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Quiz Page ────────────────────────────────────────────────────────────────

class QuizPage extends StatefulWidget {
  final List<QuizQuestion> questions;
  const QuizPage({super.key, required this.questions});

  @override
  State<QuizPage> createState() => _QuizPageState();
}

class _QuizPageState extends State<QuizPage> {
  int  _currentIndex  = 0;
  int? _selectedAnswer;
  bool _answered      = false;
  int  _score         = 0;

  QuizQuestion get _current     => widget.questions[_currentIndex];
  bool get _isLastQuestion      =>
      _currentIndex == widget.questions.length - 1;

  void _selectAnswer(int index) {
    if (_answered) return;
    setState(() {
      _selectedAnswer = index;
      _answered       = true;
      if (index == _current.correctIndex) _score++;
    });
  }

  void _next() {
    if (_isLastQuestion) {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) =>
              ResultPage(score: _score, total: widget.questions.length),
        ),
      );
    } else {
      setState(() {
        _currentIndex++;
        _selectedAnswer = null;
        _answered       = false;
      });
    }
  }

  Color _choiceColor(int index) {
    if (!_answered)                     return Colors.white;
    if (index == _current.correctIndex) return const Color(0xFFE8F5E9);
    if (index == _selectedAnswer)       return const Color(0xFFFFEBEE);
    return Colors.white;
  }

  Color _choiceBorderColor(int index) {
    if (!_answered)                     return Colors.grey.shade200;
    if (index == _current.correctIndex) return Colors.green;
    if (index == _selectedAnswer)       return Colors.red;
    return Colors.grey.shade200;
  }

  IconData? _choiceIcon(int index) {
    if (!_answered)                     return null;
    if (index == _current.correctIndex) return Icons.check_circle_rounded;
    if (index == _selectedAnswer)       return Icons.cancel_rounded;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final progress =
        (_currentIndex + 1) / widget.questions.length;

    return Scaffold(
      backgroundColor: const Color(0xFFF5F3FF),
      appBar: AppBar(
        backgroundColor: Colors.deepPurple,
        foregroundColor: Colors.white,
        title: Text(
            'Question ${_currentIndex + 1} of ${widget.questions.length}'),
        centerTitle: true,
        leading: IconButton(
          icon:      const Icon(Icons.close),
          onPressed: () =>
              Navigator.popUntil(context, (r) => r.isFirst),
        ),
      ),
      body: Column(
        children: [
          LinearProgressIndicator(
            value:           progress,
            backgroundColor: Colors.deepPurple.shade100,
            valueColor:
                const AlwaysStoppedAnimation(Colors.deepPurple),
            minHeight: 5,
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: Chip(
                      label: Text('Score: $_score',
                          style: const TextStyle(
                              fontWeight: FontWeight.bold)),
                      backgroundColor: Colors.deepPurple.shade50,
                      labelStyle:
                          const TextStyle(color: Colors.deepPurple),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color:        Colors.deepPurple,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text(
                      _current.question,
                      style: const TextStyle(
                        color:      Colors.white,
                        fontSize:   17,
                        fontWeight: FontWeight.w600,
                        height:     1.5,
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  ...List.generate(_current.choices.length, (i) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: GestureDetector(
                        onTap: () => _selectAnswer(i),
                        child: AnimatedContainer(
                          duration:
                              const Duration(milliseconds: 250),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 14),
                          decoration: BoxDecoration(
                            color:  _choiceColor(i),
                            border: Border.all(
                                color: _choiceBorderColor(i),
                                width: 2),
                            borderRadius: BorderRadius.circular(14),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.04),
                                blurRadius: 6,
                              ),
                            ],
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _current.choices[i],
                                  style: const TextStyle(
                                    fontSize:   15,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ),
                              if (_choiceIcon(i) != null)
                                Icon(
                                  _choiceIcon(i),
                                  color: i == _current.correctIndex
                                      ? Colors.green
                                      : Colors.red,
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  }),
                  if (_answered) ...[
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color:  Colors.amber.shade50,
                        border: Border.all(
                            color: Colors.amber.shade200),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.lightbulb_rounded,
                              color: Colors.amber, size: 20),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              _current.explanation,
                              style: const TextStyle(
                                  fontSize: 14, height: 1.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      height: 52,
                      child: ElevatedButton(
                        onPressed: _next,
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.deepPurple,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                              borderRadius:
                                  BorderRadius.circular(14)),
                        ),
                        child: Text(
                          _isLastQuestion
                              ? 'See Results'
                              : 'Next Question',
                          style: const TextStyle(
                            fontSize:   16,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Result Page ──────────────────────────────────────────────────────────────

class ResultPage extends StatelessWidget {
  final int score;
  final int total;
  const ResultPage(
      {super.key, required this.score, required this.total});

  String get _message {
    final pct = score / total;
    if (pct == 1.0) return '🏆 Perfect Score!';
    if (pct >= 0.8) return '🎉 Great Job!';
    if (pct >= 0.6) return '👍 Good Effort!';
    if (pct >= 0.4) return '📚 Keep Studying!';
    return '💪 Don\'t Give Up!';
  }

  Color get _scoreColor {
    final pct = score / total;
    if (pct >= 0.8) return Colors.green;
    if (pct >= 0.6) return Colors.orange;
    return Colors.red;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F3FF),
      appBar: AppBar(
        backgroundColor:           Colors.deepPurple,
        foregroundColor:           Colors.white,
        title:                     const Text('Quiz Results'),
        centerTitle:               true,
        automaticallyImplyLeading: false,
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(32),
                decoration: BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color:      _scoreColor.withOpacity(0.3),
                      blurRadius: 30,
                    ),
                  ],
                ),
                child: Text(
                  '$score/$total',
                  style: TextStyle(
                    fontSize:   52,
                    fontWeight: FontWeight.bold,
                    color:      _scoreColor,
                  ),
                ),
              ),
              const SizedBox(height: 32),
              Text(
                _message,
                style: const TextStyle(
                    fontSize: 28, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 12),
              Text(
                'You answered $score out of $total questions correctly.',
                textAlign: TextAlign.center,
                style:
                    const TextStyle(fontSize: 16, color: Colors.grey),
              ),
              const SizedBox(height: 48),
              SizedBox(
                width:  double.infinity,
                height: 54,
                child: ElevatedButton.icon(
                  onPressed: () =>
                      Navigator.popUntil(context, (r) => r.isFirst),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.deepPurple,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14)),
                  ),
                  icon:  const Icon(Icons.refresh_rounded),
                  label: const Text(
                    'Try Another Text',
                    style: TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}