import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'main.dart'; // QuizQuestion

// ─── Saved Texts Page (History List) ─────────────────────────────────────────

class SavedTextsPage extends StatefulWidget {
  final String userId; // Firebase UID
  const SavedTextsPage({super.key, required this.userId});

  @override
  State<SavedTextsPage> createState() => _SavedTextsPageState();
}

class _SavedTextsPageState extends State<SavedTextsPage> {
  // Firestore reference for this user's history
  CollectionReference get _historyRef => FirebaseFirestore.instance
      .collection('users')
      .doc(widget.userId)
      .collection('history');

  // ── Delete one entry ──────────────────────────────────────────
  Future<void> _delete(String docId) async {
    await _historyRef.doc(docId).delete();
  }

  // ── Clear all entries ─────────────────────────────────────────
  Future<void> _clearAll() async {
    final snapshot = await _historyRef.get();
    for (final doc in snapshot.docs) {
      await doc.reference.delete();
    }
  }

  // ── Helpers ───────────────────────────────────────────────────
  String _formatDate(String isoDate) {
    final dt     = DateTime.parse(isoDate).toLocal();
    final hour   = dt.hour > 12
        ? dt.hour - 12
        : (dt.hour == 0 ? 12 : dt.hour);
    final period = dt.hour >= 12 ? 'PM' : 'AM';
    return '${dt.month}/${dt.day}/${dt.year} · '
        '$hour:${dt.minute.toString().padLeft(2, '0')} $period';
  }

  List<QuizQuestion> _parseQuestions(List<dynamic> raw) {
    return raw
        .map((e) => QuizQuestion.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  // ─────────────────────────────────────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F3FF),
      appBar: AppBar(
        backgroundColor: Colors.deepPurple,
        foregroundColor: Colors.white,
        title: const Text(
          'History',
          style: TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip:   'Clear all history',
            icon:      const Icon(Icons.delete_sweep_rounded),
            onPressed: _confirmClearAll,
          ),
        ],
      ),
      // ── StreamBuilder: real-time Firestore updates ────────────
      body: StreamBuilder<QuerySnapshot>(
        stream: _historyRef
            .orderBy('saved_at', descending: true)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
              child: CircularProgressIndicator(color: Colors.deepPurple),
            );
          }
          if (snapshot.hasError) {
            return Center(child: Text('Error: ${snapshot.error}'));
          }

          final docs = snapshot.data?.docs ?? [];

          if (docs.isEmpty) return _buildEmpty();

          return RefreshIndicator(
            color:     Colors.deepPurple,
            onRefresh: () async {}, // StreamBuilder auto-refreshes
            child: ListView.separated(
              padding:          const EdgeInsets.all(16),
              itemCount:        docs.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                final doc  = docs[index];
                final data = doc.data()! as Map<String, dynamic>;
                final questions =
                    _parseQuestions(data['questions'] as List<dynamic>);

                return Dismissible(
                  key:       Key(doc.id),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding:   const EdgeInsets.only(right: 20),
                    decoration: BoxDecoration(
                      color:        Colors.red.shade400,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(Icons.delete_rounded,
                        color: Colors.white, size: 26),
                  ),
                  confirmDismiss: (_) =>
                      _confirmDelete(data['title'] as String),
                  onDismissed: (_) => _delete(doc.id),
                  child: _buildCard(doc.id, data, questions),
                );
              },
            ),
          );
        },
      ),
    );
  }

  // ── Empty state ───────────────────────────────────────────────
  Widget _buildEmpty() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.history_rounded,
              size: 72, color: Colors.grey.shade300),
          const SizedBox(height: 16),
          Text('No history yet.',
              style: TextStyle(fontSize: 16, color: Colors.grey.shade500)),
          const SizedBox(height: 6),
          Text('Generate a quiz to see it here!',
              style: TextStyle(fontSize: 13, color: Colors.grey.shade400)),
        ],
      ),
    );
  }

  // ── History card ──────────────────────────────────────────────
  Widget _buildCard(
    String               docId,
    Map<String, dynamic> data,
    List<QuizQuestion>   questions,
  ) {
    return Container(
      decoration: BoxDecoration(
        color:        Colors.white,
        borderRadius: BorderRadius.circular(14),
        boxShadow: [
          BoxShadow(
            color:      Colors.deepPurple.withOpacity(0.06),
            blurRadius: 8,
          ),
        ],
      ),
      child: Column(
        children: [
          // ── Card header ───────────────────────────────────────
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color:        Colors.deepPurple.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(Icons.article_rounded,
                      color: Colors.deepPurple, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        data['title'] as String,
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          fontSize:   14,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(Icons.access_time_rounded,
                              size: 12, color: Colors.grey.shade400),
                          const SizedBox(width: 4),
                          Text(
                            _formatDate(data['saved_at'] as String),
                            style: TextStyle(
                              fontSize: 11,
                              color:    Colors.grey.shade400,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color:        Colors.deepPurple.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(
                          '${questions.length} question${questions.length == 1 ? '' : 's'}',
                          style: const TextStyle(
                            fontSize:   11,
                            color:      Colors.deepPurple,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          Divider(height: 1, thickness: 1, color: Colors.grey.shade100),

          // ── Action buttons ────────────────────────────────────
          Row(
            children: [
              Expanded(
                child: TextButton.icon(
                  onPressed: () => Navigator.pop(
                      context, data['content'] as String),
                  icon:  const Icon(Icons.edit_rounded, size: 16),
                  label: const Text('Load Text',
                      style: TextStyle(fontSize: 13)),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.deepPurple,
                    padding:
                        const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              Container(
                  width: 1, height: 28, color: Colors.grey.shade100),
              Expanded(
                child: TextButton.icon(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => QuizReviewPage(
                        title:     data['title']    as String,
                        content:   data['content']  as String,
                        questions: questions,
                        savedAt:   data['saved_at'] as String,
                      ),
                    ),
                  ),
                  icon:  const Icon(Icons.quiz_rounded, size: 16),
                  label: const Text('View Quiz',
                      style: TextStyle(fontSize: 13)),
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.deepPurple,
                    padding:
                        const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ── Confirm: delete one ───────────────────────────────────────
  Future<bool> _confirmDelete(String title) async {
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16)),
            title: const Text('Delete entry?',
                style: TextStyle(fontWeight: FontWeight.bold)),
            content: Text(
              'Remove "$title" from your history?\nThis cannot be undone.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.red.shade400,
                  foregroundColor: Colors.white,
                ),
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Delete'),
              ),
            ],
          ),
        ) ??
        false;
  }

  // ── Confirm: clear all ────────────────────────────────────────
  Future<void> _confirmClearAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16)),
        title: const Text('Clear all history?',
            style: TextStyle(fontWeight: FontWeight.bold)),
        content:
            const Text('This will permanently delete all quiz history.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade400,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Clear All'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _clearAll();
  }
}

// ─── Quiz Review Page ─────────────────────────────────────────────────────────

class QuizReviewPage extends StatefulWidget {
  final String             title;
  final String             content;
  final List<QuizQuestion> questions;
  final String             savedAt;

  const QuizReviewPage({
    super.key,
    required this.title,
    required this.content,
    required this.questions,
    required this.savedAt,
  });

  @override
  State<QuizReviewPage> createState() => _QuizReviewPageState();
}

class _QuizReviewPageState extends State<QuizReviewPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F3FF),
      appBar: AppBar(
        backgroundColor: Colors.deepPurple,
        foregroundColor: Colors.white,
        title: Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        bottom: TabBar(
          controller:           _tabController,
          indicatorColor:       Colors.white,
          labelColor:           Colors.white,
          unselectedLabelColor: Colors.white60,
          labelStyle:
              const TextStyle(fontWeight: FontWeight.bold),
          tabs: const [
            Tab(icon: Icon(Icons.article_rounded), text: 'Source Text'),
            Tab(icon: Icon(Icons.quiz_rounded),    text: 'Quiz'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _SourceTextTab(content: widget.content),
          _QuizAnswerTab(questions: widget.questions),
        ],
      ),
    );
  }
}

// ── Source Text Tab ───────────────────────────────────────────────────────────

class _SourceTextTab extends StatelessWidget {
  final String content;
  const _SourceTextTab({required this.content});

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color:        Colors.white,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [
            BoxShadow(
              color:      Colors.deepPurple.withOpacity(0.06),
              blurRadius: 10,
            ),
          ],
        ),
        child: SelectableText(
          content,
          style: const TextStyle(fontSize: 15, height: 1.7),
        ),
      ),
    );
  }
}

// ── Quiz Answer Tab ───────────────────────────────────────────────────────────

class _QuizAnswerTab extends StatelessWidget {
  final List<QuizQuestion> questions;
  const _QuizAnswerTab({required this.questions});

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      padding:     const EdgeInsets.all(16),
      itemCount:   questions.length,
      itemBuilder: (context, qIndex) {
        final q = questions[qIndex];
        return Container(
          margin: const EdgeInsets.only(bottom: 16),
          decoration: BoxDecoration(
            color:        Colors.white,
            borderRadius: BorderRadius.circular(16),
            boxShadow: [
              BoxShadow(
                color:      Colors.deepPurple.withOpacity(0.06),
                blurRadius: 8,
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Question header ───────────────────────────
              Container(
                width:   double.infinity,
                padding: const EdgeInsets.all(16),
                decoration: const BoxDecoration(
                  color:        Colors.deepPurple,
                  borderRadius: BorderRadius.vertical(
                      top: Radius.circular(16)),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color:        Colors.white.withOpacity(0.2),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        'Q${qIndex + 1}',
                        style: const TextStyle(
                          color:      Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize:   12,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        q.question,
                        style: const TextStyle(
                          color:      Colors.white,
                          fontSize:   15,
                          fontWeight: FontWeight.w600,
                          height:     1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // ── Choices ───────────────────────────────────
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
                child: Column(
                  children: List.generate(q.choices.length, (cIndex) {
                    final isCorrect = cIndex == q.correctIndex;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 11),
                      decoration: BoxDecoration(
                        color: isCorrect
                            ? const Color(0xFFE8F5E9)
                            : Colors.grey.shade50,
                        border: Border.all(
                          color: isCorrect
                              ? Colors.green
                              : Colors.grey.shade200,
                          width: isCorrect ? 2 : 1,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              q.choices[cIndex],
                              style: TextStyle(
                                fontSize:   14,
                                fontWeight: isCorrect
                                    ? FontWeight.w700
                                    : FontWeight.normal,
                                color: isCorrect
                                    ? Colors.green.shade800
                                    : Colors.black87,
                              ),
                            ),
                          ),
                          if (isCorrect)
                            const Icon(Icons.check_circle_rounded,
                                color: Colors.green, size: 20),
                        ],
                      ),
                    );
                  }),
                ),
              ),

              // ── Explanation ───────────────────────────────
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 12, 14),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color:  Colors.amber.shade50,
                    border: Border.all(color: Colors.amber.shade200),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.lightbulb_rounded,
                          color: Colors.amber, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          q.explanation,
                          style: const TextStyle(
                              fontSize: 13, height: 1.5),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}