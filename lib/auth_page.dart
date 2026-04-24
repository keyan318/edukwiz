import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'main.dart'; // QuizGeneratorPage

class AuthPage extends StatefulWidget {
  const AuthPage({super.key});

  @override
  State<AuthPage> createState() => _AuthPageState();
}

class _AuthPageState extends State<AuthPage>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;

  // Login controllers
  final _loginEmailController    = TextEditingController();
  final _loginPasswordController = TextEditingController();

  // Register controllers
  final _regUsernameController = TextEditingController();
  final _regEmailController    = TextEditingController();
  final _regPasswordController = TextEditingController();
  final _regConfirmController  = TextEditingController();

  bool   _loginLoading         = false;
  bool   _regLoading           = false;
  String _loginError           = '';
  String _regError             = '';
  bool   _loginPasswordVisible = false;
  bool   _regPasswordVisible   = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _tabController.addListener(() => setState(() {
          _loginError = '';
          _regError   = '';
        }));
  }

  @override
  void dispose() {
    _tabController.dispose();
    _loginEmailController.dispose();
    _loginPasswordController.dispose();
    _regUsernameController.dispose();
    _regEmailController.dispose();
    _regPasswordController.dispose();
    _regConfirmController.dispose();
    super.dispose();
  }

  // ── Login ─────────────────────────────────────────────────────

  Future<void> _login() async {
    final email    = _loginEmailController.text.trim();
    final password = _loginPasswordController.text;

    if (email.isEmpty || password.isEmpty) {
      setState(() => _loginError = 'Please fill in all fields.');
      return;
    }

    setState(() {
      _loginLoading = true;
      _loginError   = '';
    });

    try {
      final credential = await FirebaseAuth.instance
          .signInWithEmailAndPassword(email: email, password: password);

      final user = credential.user;
      if (!mounted) return;

      // Use displayName if set, otherwise fall back to email prefix
      final username =
          (user?.displayName != null && user!.displayName!.isNotEmpty)
              ? user.displayName!
              : email.split('@')[0];

      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => QuizGeneratorPage(
            userId:   user!.uid, // ✅ String UID — no .hashCode
            username: username,
          ),
        ),
      );
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() {
        _loginLoading = false;
        _loginError   = _friendlyError(e.code);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loginLoading = false;
        _loginError   = 'Something went wrong. Please try again.';
      });
    }
  }

  // ── Register ──────────────────────────────────────────────────

  Future<void> _register() async {
    final username = _regUsernameController.text.trim();
    final email    = _regEmailController.text.trim();
    final password = _regPasswordController.text;
    final confirm  = _regConfirmController.text;

    // Validation
    if (username.isEmpty || email.isEmpty ||
        password.isEmpty || confirm.isEmpty) {
      setState(() => _regError = 'Please fill in all fields.');
      return;
    }
    if (username.length < 3) {
      setState(
          () => _regError = 'Username must be at least 3 characters.');
      return;
    }
    if (!email.contains('@')) {
      setState(() => _regError = 'Please enter a valid email address.');
      return;
    }
    if (password.length < 6) {
      setState(
          () => _regError = 'Password must be at least 6 characters.');
      return;
    }
    if (password != confirm) {
      setState(() => _regError = 'Passwords do not match.');
      return;
    }

    setState(() {
      _regLoading = true;
      _regError   = '';
    });

    try {
      // Create user with Firebase Auth
      final credential = await FirebaseAuth.instance
          .createUserWithEmailAndPassword(
              email: email, password: password);

      // Save the username as displayName in Firebase
      await credential.user?.updateDisplayName(username);

      if (!mounted) return;

      _regUsernameController.clear();
      _regEmailController.clear();
      _regPasswordController.clear();
      _regConfirmController.clear();
      _tabController.animateTo(0);

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content:         Text('Account created! Please log in.'),
          backgroundColor: Colors.green,
        ),
      );
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      setState(() => _regError = _friendlyError(e.code));
    } catch (e) {
      if (!mounted) return;
      setState(
          () => _regError = 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _regLoading = false);
    }
  }

  // ── Friendly Firebase error messages ──────────────────────────

  String _friendlyError(String code) {
    switch (code) {
      case 'user-not-found':
        return 'No account found with this email.';
      case 'wrong-password':
        return 'Incorrect password. Please try again.';
      case 'invalid-credential':
        return 'Invalid email or password.';
      case 'email-already-in-use':
        return 'This email is already registered.';
      case 'invalid-email':
        return 'Please enter a valid email address.';
      case 'weak-password':
        return 'Password must be at least 6 characters.';
      case 'too-many-requests':
        return 'Too many attempts. Please try again later.';
      case 'network-request-failed':
        return 'No internet connection.';
      default:
        return 'An error occurred. Please try again.';
    }
  }

  // ── UI Helpers ────────────────────────────────────────────────

  Widget _buildTextField({
    required TextEditingController controller,
    required String                label,
    required IconData              icon,
    bool          isPassword      = false,
    bool          passwordVisible = false,
    VoidCallback? onTogglePassword,
    TextInputType keyboardType    = TextInputType.text,
  }) {
    return TextField(
      controller:   controller,
      obscureText:  isPassword && !passwordVisible,
      keyboardType: keyboardType,
      style:        const TextStyle(fontSize: 15),
      decoration: InputDecoration(
        labelText:  label,
        prefixIcon: Icon(icon, color: Colors.deepPurple),
        suffixIcon: isPassword
            ? IconButton(
                icon: Icon(
                  passwordVisible
                      ? Icons.visibility_off_rounded
                      : Icons.visibility_rounded,
                  color: Colors.grey,
                ),
                onPressed: onTogglePassword,
              )
            : null,
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12)),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide:
              const BorderSide(color: Colors.deepPurple, width: 2),
        ),
        filled:    true,
        fillColor: Colors.grey.shade50,
      ),
    );
  }

  Widget _buildErrorText(String message) {
    if (message.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: Colors.red, size: 16),
          const SizedBox(width: 6),
          Expanded(
            child: Text(message,
                style:
                    const TextStyle(color: Colors.red, fontSize: 13)),
          ),
        ],
      ),
    );
  }

  // ── Login Tab ──────────────────────────────────────────────────

  Widget _buildLoginTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          _buildTextField(
            controller:   _loginEmailController,
            label:        'Email',
            icon:         Icons.email_rounded,
            keyboardType: TextInputType.emailAddress,
          ),
          const SizedBox(height: 16),
          _buildTextField(
            controller:       _loginPasswordController,
            label:            'Password',
            icon:             Icons.lock_rounded,
            isPassword:       true,
            passwordVisible:  _loginPasswordVisible,
            onTogglePassword: () => setState(
                () => _loginPasswordVisible = !_loginPasswordVisible),
          ),
          _buildErrorText(_loginError),
          const SizedBox(height: 24),
          SizedBox(
            height: 52,
            child: ElevatedButton.icon(
              onPressed: _loginLoading ? null : _login,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.deepPurple,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              icon: _loginLoading
                  ? const SizedBox(
                      width:  20,
                      height: 20,
                      child:  CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2),
                    )
                  : const Icon(Icons.login_rounded),
              label: Text(
                _loginLoading ? 'Logging in...' : 'Log In',
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextButton(
            onPressed: () => _tabController.animateTo(1),
            child: const Text(
              "Don't have an account? Register here",
              style: TextStyle(color: Colors.deepPurple),
            ),
          ),
        ],
      ),
    );
  }

  // ── Register Tab ───────────────────────────────────────────────

  Widget _buildRegisterTab() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 8),
          _buildTextField(
            controller: _regUsernameController,
            label:      'Username',
            icon:       Icons.person_rounded,
          ),
          const SizedBox(height: 16),
          _buildTextField(
            controller:   _regEmailController,
            label:        'Email',
            icon:         Icons.email_rounded,
            keyboardType: TextInputType.emailAddress,
          ),
          const SizedBox(height: 16),
          _buildTextField(
            controller:       _regPasswordController,
            label:            'Password',
            icon:             Icons.lock_rounded,
            isPassword:       true,
            passwordVisible:  _regPasswordVisible,
            onTogglePassword: () => setState(
                () => _regPasswordVisible = !_regPasswordVisible),
          ),
          const SizedBox(height: 16),
          _buildTextField(
            controller:       _regConfirmController,
            label:            'Confirm Password',
            icon:             Icons.lock_outline_rounded,
            isPassword:       true,
            passwordVisible:  _regPasswordVisible,
            onTogglePassword: () => setState(
                () => _regPasswordVisible = !_regPasswordVisible),
          ),
          _buildErrorText(_regError),
          const SizedBox(height: 24),
          SizedBox(
            height: 52,
            child: ElevatedButton.icon(
              onPressed: _regLoading ? null : _register,
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.deepPurple,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
              ),
              icon: _regLoading
                  ? const SizedBox(
                      width:  20,
                      height: 20,
                      child:  CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2),
                    )
                  : const Icon(Icons.person_add_rounded),
              label: Text(
                _regLoading ? 'Creating Account...' : 'Create Account',
                style: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.bold),
              ),
            ),
          ),
          const SizedBox(height: 16),
          TextButton(
            onPressed: () => _tabController.animateTo(0),
            child: const Text(
              'Already have an account? Log in',
              style: TextStyle(color: Colors.deepPurple),
            ),
          ),
        ],
      ),
    );
  }

  // ── Build ──────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F3FF),
      body: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 40),

            // ── Logo / branding ──────────────────────────────────
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.deepPurple,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color:      Colors.deepPurple.withOpacity(0.4),
                    blurRadius: 20,
                  ),
                ],
              ),
              child: const Icon(Icons.quiz_rounded,
                  color: Colors.white, size: 40),
            ),
            const SizedBox(height: 16),
            const Text(
              'EduKwiz',
              style: TextStyle(
                fontSize:   24,
                fontWeight: FontWeight.bold,
                color:      Colors.deepPurple,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Sign in to save your quizzes',
              style:
                  TextStyle(fontSize: 14, color: Colors.grey.shade600),
            ),
            const SizedBox(height: 32),

            // ── Tab bar ──────────────────────────────────────────
            Container(
              margin: const EdgeInsets.symmetric(horizontal: 24),
              decoration: BoxDecoration(
                color:        Colors.deepPurple.shade50,
                borderRadius: BorderRadius.circular(12),
              ),
              child: TabBar(
                controller: _tabController,
                indicator: BoxDecoration(
                  color:        Colors.deepPurple,
                  borderRadius: BorderRadius.circular(10),
                ),
                indicatorSize:        TabBarIndicatorSize.tab,
                labelColor:           Colors.white,
                unselectedLabelColor: Colors.deepPurple,
                labelStyle:
                    const TextStyle(fontWeight: FontWeight.bold),
                tabs: const [
                  Tab(text: 'Log In'),
                  Tab(text: 'Register'),
                ],
              ),
            ),

            // ── Tab content ──────────────────────────────────────
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  _buildLoginTab(),
                  _buildRegisterTab(),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}