import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _nameController = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  
  bool _isLogin = true;
  bool _isLoading = false;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _authenticate() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() => _isLoading = true);

    try {
      final FirebaseAuth auth = FirebaseAuth.instance;
      
      print('🔥 Starting authentication process...');
      print('📧 Email: ${_emailController.text.trim()}');
      print('🔐 Mode: ${_isLogin ? 'Login' : 'Register'}');
      
      if (_isLogin) {
        // Login
        print('🔑 Attempting login...');
        final credential = await auth.signInWithEmailAndPassword(
          email: _emailController.text.trim(),
          password: _passwordController.text,
        );
        print('✅ Login successful: ${credential.user?.uid}');
        
      } else {
        // Register
        print('📝 Attempting registration...');
        final credential = await auth.createUserWithEmailAndPassword(
          email: _emailController.text.trim(),
          password: _passwordController.text,
        );

        print('✅ Registration successful: ${credential.user?.uid}');
        print('👤 User: ${credential.user}');

        // Create user document in Firestore
        print('💾 Creating user document in Firestore...');
        try {
          await FirebaseFirestore.instance
              .collection('users')
              .doc(credential.user!.uid)
              .set({
            'name': _nameController.text.trim(),
            'email': _emailController.text.trim(),
            'uid': credential.user!.uid,
            'isOnline': true,
            'lastSeen': FieldValue.serverTimestamp(),
          });
          print('✅ User document created successfully');
          
          // Verify the document was created
          final doc = await FirebaseFirestore.instance
              .collection('users')
              .doc(credential.user!.uid)
              .get();
          print('🔍 Document verification: ${doc.exists ? 'EXISTS' : 'NOT FOUND'}');
          if (doc.exists) {
            print('📄 Document data: ${doc.data()}');
          }
          
        } catch (firestoreError) {
          print('❌ Firestore error: $firestoreError');
          print('🔒 Check your Firestore security rules!');
          
          // Show specific Firestore error
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('Account created but profile setup failed: $firestoreError'),
              backgroundColor: Colors.orange,
              duration: const Duration(seconds: 5),
            ),
          );
          return; // Don't throw here, account was created successfully
        }
      }
      
      print('🎉 Authentication completed successfully!');
      
    } on FirebaseAuthException catch (e) {
      print('❌ Firebase Auth Error: ${e.code}');
      print('📝 Error message: ${e.message}');
      
      String userFriendlyMessage;
      switch (e.code) {
        case 'weak-password':
          userFriendlyMessage = 'The password is too weak.';
          break;
        case 'email-already-in-use':
          userFriendlyMessage = 'An account already exists for this email.';
          break;
        case 'invalid-email':
          userFriendlyMessage = 'The email address is invalid.';
          break;
        case 'user-not-found':
          userFriendlyMessage = 'No user found for this email.';
          break;
        case 'wrong-password':
          userFriendlyMessage = 'Wrong password provided.';
          break;
        case 'network-request-failed':
          userFriendlyMessage = 'Network error. Check your internet connection.';
          break;
        default:
          userFriendlyMessage = e.message ?? 'Authentication failed';
      }
      
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(userFriendlyMessage),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 5),
        ),
      );
    } catch (e) {
      print('❌ Unexpected error: $e');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Unexpected error: $e'),
          backgroundColor: Colors.red,
          duration: const Duration(seconds: 5),
        ),
      );
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_isLogin ? 'Login' : 'Register'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(
                Icons.phone,
                size: 80,
                color: Colors.blue,
              ),
              const SizedBox(height: 32),
              
              if (!_isLogin) ...[
                TextFormField(
                  controller: _nameController,
                  decoration: const InputDecoration(
                    labelText: 'Name',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter your name';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
              ],
              
              TextFormField(
                controller: _emailController,
                decoration: const InputDecoration(
                  labelText: 'Email',
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.emailAddress,
                validator: (value) {
                  if (value == null || value.trim().isEmpty) {
                    return 'Please enter your email';
                  }
                  if (!value.contains('@')) {
                    return 'Please enter a valid email';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              
              TextFormField(
                controller: _passwordController,
                decoration: const InputDecoration(
                  labelText: 'Password',
                  border: OutlineInputBorder(),
                ),
                obscureText: true,
                validator: (value) {
                  if (value == null || value.isEmpty) {
                    return 'Please enter your password';
                  }
                  if (value.length < 6) {
                    return 'Password must be at least 6 characters';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 24),
              
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: _isLoading ? null : _authenticate,
                  style: ElevatedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  child: _isLoading
                      ? const CircularProgressIndicator()
                      : Text(_isLogin ? 'Login' : 'Register'),
                ),
              ),
              const SizedBox(height: 16),
              
              TextButton(
                onPressed: () {
                  setState(() {
                    _isLogin = !_isLogin;
                  });
                },
                child: Text(
                  _isLogin
                      ? "Don't have an account? Register"
                      : 'Already have an account? Login',
                ),
              ),
              
              // Debug info
              const SizedBox(height: 24),
              Card(
                color: Colors.grey.shade100,
                child: Padding(
                  padding: const EdgeInsets.all(8.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Debug Info:', style: TextStyle(fontWeight: FontWeight.bold)),
                      Text('Current User: ${FirebaseAuth.instance.currentUser?.email ?? 'None'}'),
                      Text('Auth State: ${FirebaseAuth.instance.currentUser != null ? 'Signed In' : 'Signed Out'}'),
                    ],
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