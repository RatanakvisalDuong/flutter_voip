import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:permission_handler/permission_handler.dart';
import '../services/webrtc_service.dart';
import 'call_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({Key? key}) : super(key: key);

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final WebRTCService _webrtcService = WebRTCService();
  final FirebaseAuth _auth = FirebaseAuth.instance;
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  
  String _currentUserName = '';
  bool _isInitialized = false;
  String? _errorMessage;
  
  @override
  void initState() {
    super.initState();
    _initializeServices();
  }

  Future<void> _initializeServices() async {
    try {
      print('🚀 Starting HomeScreen initialization...');
      
      // Request permissions first
      print('📱 Requesting permissions...');
      await _requestPermissions();
      
      // Get current user info (this should work even if user doc doesn't exist yet)
      print('👤 Getting current user info...');
      await _getCurrentUserInfo();
      
      // Create user document if it doesn't exist
      await _ensureUserDocumentExists();
      
      // Update user online status
      print('🟢 Updating online status...');
      await _updateOnlineStatus(true);
      
      // Initialize WebRTC only if permissions are granted
      final micPermission = await Permission.microphone.status;
      if (micPermission.isGranted) {
        print('🌐 Initializing WebRTC...');
        await _webrtcService.initialize();
        print('✅ WebRTC initialized successfully');
      } else {
        print('⚠️ Microphone permission not granted, WebRTC disabled');
        setState(() {
          _errorMessage = 'Microphone permission required for calls';
        });
      }
      
      // Listen for incoming calls
      print('📞 Setting up call listener...');
      _listenForIncomingCalls();
      
      setState(() {
        _isInitialized = true;
      });
      
      print('✅ HomeScreen initialization completed successfully!');
      
    } catch (e, stackTrace) {
      print('❌ HomeScreen initialization failed: $e');
      print('📍 Stack trace: $stackTrace');
      setState(() {
        _errorMessage = 'Failed to initialize: $e';
        _isInitialized = true; // Still show UI with error
      });
    }
  }

  Future<void> _requestPermissions() async {
    try {
      final status = await Permission.microphone.request();
      print('🎤 Microphone permission: $status');
      
      if (status.isDenied) {
        print('⚠️ Microphone permission denied');
      }
    } catch (e) {
      print('❌ Permission request failed: $e');
      // Don't throw here, continue with initialization
    }
  }

  Future<void> _getCurrentUserInfo() async {
    try {
      final currentUser = _auth.currentUser;
      if (currentUser == null) {
        print('❌ No current user found');
        return;
      }
      
      print('👤 Current user: ${currentUser.uid}');
      
      final doc = await _firestore
          .collection('users')
          .doc(currentUser.uid)
          .get();
      
      if (doc.exists && doc.data() != null) {
        final data = doc.data()!;
        setState(() {
          _currentUserName = data['name'] ?? currentUser.email ?? 'Unknown User';
        });
        print('✅ User info loaded: $_currentUserName');
      } else {
        print('⚠️ User document does not exist, will create it');
        setState(() {
          _currentUserName = currentUser.email ?? 'Unknown User';
        });
      }
    } catch (e) {
      print('❌ Failed to get current user info: $e');
      // Set fallback name
      setState(() {
        _currentUserName = _auth.currentUser?.email ?? 'Unknown User';
      });
    }
  }

  Future<void> _ensureUserDocumentExists() async {
    try {
      final currentUser = _auth.currentUser;
      if (currentUser == null) return;
      
      final doc = await _firestore
          .collection('users')
          .doc(currentUser.uid)
          .get();
      
      if (!doc.exists) {
        print('📝 Creating user document...');
        await _firestore
            .collection('users')
            .doc(currentUser.uid)
            .set({
          'name': currentUser.displayName ?? _currentUserName,
          'email': currentUser.email ?? '',
          'uid': currentUser.uid,
          'isOnline': true,
          'lastSeen': FieldValue.serverTimestamp(),
          'createdAt': FieldValue.serverTimestamp(),
        });
        print('✅ User document created');
      }
    } catch (e) {
      print('❌ Failed to ensure user document exists: $e');
      // Don't throw, this is not critical for app functionality
    }
  }

  Future<void> _updateOnlineStatus(bool isOnline) async {
    try {
      final currentUser = _auth.currentUser;
      if (currentUser == null) return;
      
      await _firestore
          .collection('users')
          .doc(currentUser.uid)
          .update({
        'isOnline': isOnline,
        'lastSeen': FieldValue.serverTimestamp(),
      });
      print('✅ Online status updated: $isOnline');
    } catch (e) {
      print('❌ Failed to update online status: $e');
      // Don't throw, this is not critical
    }
  }

  void _listenForIncomingCalls() {
    try {
      final currentUser = _auth.currentUser;
      if (currentUser == null) return;
      
      _firestore
          .collection('calls')
          .where('calleeId', isEqualTo: currentUser.uid)
          .where('status', isEqualTo: 'calling')
          .snapshots()
          .listen(
            (snapshot) {
              for (var doc in snapshot.docs) {
                _showIncomingCallDialog(doc.id, doc.data());
              }
            },
            onError: (error) {
              print('❌ Error listening for incoming calls: $error');
            },
          );
      print('✅ Incoming call listener set up');
    } catch (e) {
      print('❌ Failed to set up incoming call listener: $e');
    }
  }

  void _showIncomingCallDialog(String callId, Map<String, dynamic> callData) {
    if (!mounted) return;
    
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => IncomingCallDialog(
        callId: callId,
        callerName: callData['callerName'] ?? 'Unknown',
        onAccept: () async {
          Navigator.of(context).pop();
          
          // Initialize WebRTC for incoming call
          try {
            await _webrtcService.initialize();
          } catch (e) {
            print('❌ Failed to initialize WebRTC for incoming call: $e');
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text('Failed to initialize call: $e'),
                  backgroundColor: Colors.red,
                ),
              );
            }
            return;
          }
          
          if (mounted) {
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(
                builder: (context) => CallScreen(
                  callId: callId,
                  isIncoming: true,
                ),
              ),
            );
          }
        },
        onDecline: () async {
          try {
            await _firestore.collection('calls').doc(callId).update({
              'status': 'declined',
            });
          } catch (e) {
            print('❌ Failed to decline call: $e');
          }
          if (mounted) {
            Navigator.of(context).pop();
          }
        },
      ),
    );
  }

  Future<void> _makeCall(String targetUserId, String targetUserName) async {
    try {
      print('📞 Starting call to $targetUserName ($targetUserId)');
      
      // Check if WebRTC is properly initialized
      final micPermission = await Permission.microphone.status;
      if (!micPermission.isGranted) {
        throw Exception('Microphone permission required for calls');
      }
      
      // Reinitialize WebRTC if needed
      try {
        await _webrtcService.reinitialize();
      } catch (e) {
        print('⚠️ WebRTC reinitialize failed, trying fresh initialization: $e');
        await _webrtcService.initialize();
      }
      
      final callId = await _webrtcService.createCall(targetUserId);
      print('✅ Call created with ID: $callId');
      
      // Update call with caller name
      await _firestore.collection('calls').doc(callId).update({
        'callerName': _currentUserName,
      });
      
      if (mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (context) => CallScreen(
              callId: callId,
              isIncoming: false,
              targetUserName: targetUserName,
            ),
          ),
        );
      }
    } catch (e) {
      print('❌ Failed to start call: $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to start call: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _signOut() async {
    try {
      await _updateOnlineStatus(false);
      await _auth.signOut();
    } catch (e) {
      print('❌ Failed to sign out: $e');
      // Force sign out even if updating status fails
      await _auth.signOut();
    }
  }

  @override
  void dispose() {
    // Use async operation properly
    () async {
      try {
        await _updateOnlineStatus(false);
      } catch (e) {
        print('❌ Failed to update offline status on dispose: $e');
      }
    }();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!_isInitialized) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              const Text('Initializing VoIP...'),
              if (_errorMessage != null) ...[
                const SizedBox(height: 16),
                Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Text(
                    'Error: $_errorMessage',
                    style: const TextStyle(color: Colors.red),
                    textAlign: TextAlign.center,
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('VoIP Contacts'),
        backgroundColor: Theme.of(context).colorScheme.inversePrimary,
        actions: [
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: _signOut,
          ),
        ],
      ),
      body: Column(
        children: [
          // Current user info
          Container(
            padding: const EdgeInsets.all(16),
            color: Colors.blue.shade50,
            child: Row(
              children: [
                const Icon(Icons.person, color: Colors.blue),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Logged in as: $_currentUserName',
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
          
          // Error message display
          if (_errorMessage != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              color: Colors.orange.shade50,
              child: Text(
                'Warning: $_errorMessage',
                style: const TextStyle(color: Colors.orange),
              ),
            ),
          
          // Users list
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: _firestore
                  .collection('users')
                  .where('uid', isNotEqualTo: _auth.currentUser!.uid)
                  .snapshots(),
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return const Center(child: CircularProgressIndicator());
                }

                if (snapshot.hasError) {
                  return Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.error, size: 48, color: Colors.red),
                        const SizedBox(height: 16),
                        Text('Error loading users: ${snapshot.error}'),
                        const SizedBox(height: 16),
                        ElevatedButton(
                          onPressed: () {
                            setState(() {}); // Trigger rebuild
                          },
                          child: const Text('Retry'),
                        ),
                      ],
                    ),
                  );
                }

                if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
                  return const Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.people_outline, size: 48, color: Colors.grey),
                        SizedBox(height: 16),
                        Text('No other users found'),
                        SizedBox(height: 8),
                        Text(
                          'Ask someone else to register!',
                          style: TextStyle(color: Colors.grey),
                        ),
                      ],
                    ),
                  );
                }

                return ListView.builder(
                  itemCount: snapshot.data!.docs.length,
                  itemBuilder: (context, index) {
                    final userData = snapshot.data!.docs[index].data() 
                        as Map<String, dynamic>;
                    
                    return UserListTile(
                      userData: userData,
                      onCall: () => _makeCall(
                        userData['uid'], 
                        userData['name'] ?? 'Unknown User',
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class UserListTile extends StatelessWidget {
  final Map<String, dynamic> userData;
  final VoidCallback onCall;

  const UserListTile({
    Key? key,
    required this.userData,
    required this.onCall,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isOnline = userData['isOnline'] ?? false;
    
    return ListTile(
      leading: Stack(
        children: [
          const CircleAvatar(
            child: Icon(Icons.person),
          ),
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: isOnline ? Colors.green : Colors.grey,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
              ),
            ),
          ),
        ],
      ),
      title: Text(userData['name'] ?? 'Unknown'),
      subtitle: Text(
        isOnline ? 'Online' : 'Offline',
        style: TextStyle(
          color: isOnline ? Colors.green : Colors.grey,
        ),
      ),
      trailing: IconButton(
        icon: const Icon(Icons.phone),
        onPressed: isOnline ? onCall : null,
        color: Colors.blue,
      ),
    );
  }
}

class IncomingCallDialog extends StatelessWidget {
  final String callId;
  final String callerName;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  const IncomingCallDialog({
    Key? key,
    required this.callId,
    required this.callerName,
    required this.onAccept,
    required this.onDecline,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Incoming Call'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(
            Icons.phone_in_talk,
            size: 48,
            color: Colors.blue,
          ),
          const SizedBox(height: 16),
          Text(
            '$callerName is calling you...',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: onDecline,
          style: TextButton.styleFrom(
            foregroundColor: Colors.red,
          ),
          child: const Text('Decline'),
        ),
        ElevatedButton(
          onPressed: onAccept,
          style: ElevatedButton.styleFrom(
            backgroundColor: Colors.green,
            foregroundColor: Colors.white,
          ),
          child: const Text('Accept'),
        ),
      ],
    );
  }
}