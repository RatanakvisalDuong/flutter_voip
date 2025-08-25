import 'dart:async';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:testvoip2/models/stun_server.dart';

class WebRTCService {
  static final WebRTCService _instance = WebRTCService._internal();
  factory WebRTCService() => _instance;
  WebRTCService._internal();


  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  
  // Declare for Firestore to store user and call
  final FirebaseFirestore _firestore = FirebaseFirestore.instance;
  // Declare for user
  final FirebaseAuth _auth = FirebaseAuth.instance;
  
  // Declare to listen to call document for anything changes
  StreamSubscription? _callDocSubscription;
  // Declare to listen to ICE candidates document for anything changes like new candidates
  StreamSubscription? _candidatesSubscription;
  
  // Callbacks
  Function(MediaStream)? onRemoteStream;
  Function()? onCallEnded;
  Function(String)? onCallStateChanged;
  
  String? _currentCallId;
  bool _isInitiator = false;
  bool _hasReceivedAnswer = false;
  bool _isInitialized = false;

  // WebRTC configuration - CRITICAL: Use Plan-B to avoid addStream issues
  final Map<String, dynamic>  _configuration = stunServer;

  final Map<String, dynamic> _constraints = {
    'mandatory': {},
    'optional': [
      {'DtlsSrtpKeyAgreement': true},
    ],
  };

  Future<void> initialize() async {
    if (_isInitialized) {
      print('⚡ WebRTC already initialized, skipping...');
      return;
    }

    try {
      print('🌐 Initializing WebRTC...');
      
      // Clean up any existing connections
      await _cleanup();
      
      // Initialize WebRTC with proper error handling
      await _initializeWebRTC();
      
      _isInitialized = true;
      print('✅ WebRTC initialized successfully');
      
    } catch (e, stackTrace) {
      print('❌ WebRTC initialization failed: $e');
      print('📍 Stack trace: $stackTrace');
      _isInitialized = false;
      await _cleanup();
      rethrow;
    }
  }

  Future<void> _initializeWebRTC() async {
    try {
      // Create peer connection first
      await _createPeerConnection();
      
      // Get user media with proper error handling
      await _getUserMedia();
      
    } catch (e) {
      print('❌ WebRTC setup failed: $e');
      await _cleanup();
      rethrow;
    }
  }

  Future<void> _createPeerConnection() async {
    try {
      print('🔗 Creating peer connection with Plan-B...');
      
      _peerConnection?.close();
      _peerConnection = await createPeerConnection(_configuration, _constraints);
      
      _peerConnection!.onIceCandidate = (RTCIceCandidate candidate) {
        print('🧊 ICE candidate: ${candidate.candidate?.substring(0, 50)}...');
        _addIceCandidate(candidate);
      };

      _peerConnection!.onAddStream = (MediaStream stream) {
        print('📡 Remote stream received via onAddStream');
        _remoteStream = stream;
        onRemoteStream?.call(stream);
      };

      _peerConnection!.onConnectionState = (RTCPeerConnectionState state) {
        print('🔄 Connection state: $state');
        onCallStateChanged?.call(state.toString());
        
        if (state == RTCPeerConnectionState.RTCPeerConnectionStateClosed ||
            state == RTCPeerConnectionState.RTCPeerConnectionStateDisconnected ||
            state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
          _endCall();
        }
      };

      print('✅ Peer connection created successfully');
      
    } catch (e) {
      print('❌ Failed to create peer connection: $e');
      rethrow;
    }
  }

  Future<void> _getUserMedia() async {
    try {
      print('🎤 Requesting user media...');
      
      final Map<String, dynamic> mediaConstraints = {
        'audio': {
          'echoCancellation': true,
          'noiseSuppression': true,
          'autoGainControl': true,
        },
        'video': false, // Audio only
      };

      // Dispose previous stream if exists
      if (_localStream != null) {
        await _localStream!.dispose();
        _localStream = null;
      }

      _localStream = await navigator.mediaDevices.getUserMedia(mediaConstraints);
      
      if (_localStream != null) {
        print('✅ Local stream obtained, tracks: ${_localStream!.getTracks().length}');
        
        // CRITICAL: Use addStream for Plan-B compatibility
        _peerConnection!.addStream(_localStream!);
        print('✅ Local stream added to peer connection');
      } else {
        throw Exception('Failed to get user media stream');
      }
      
    } catch (e) {
      print('❌ Failed to get user media: $e');
      print('💡 This usually means microphone permission was denied');
      rethrow;
    }
  }

  Future<String> createCall(String targetUserId) async {
    if (!_isInitialized) {
      throw Exception('WebRTC not initialized. Call initialize() first.');
    }

    try {
      print('📞 Creating call to user: $targetUserId');
      
      _isInitiator = true;
      _hasReceivedAnswer = false;
      
      // Create call document
      final callDoc = _firestore.collection('calls').doc();
      _currentCallId = callDoc.id;

      await callDoc.set({
        'callerId': _auth.currentUser!.uid,
        'calleeId': targetUserId,
        'status': 'calling',
        'createdAt': FieldValue.serverTimestamp(),
      });

      // Listen for call updates
      _listenForCallUpdates();

      // Create offer
      print('🎯 Creating offer...');
      RTCSessionDescription offer = await _peerConnection!.createOffer();
      await _peerConnection!.setLocalDescription(offer);

      await callDoc.update({
        'offer': {
          'type': offer.type,
          'sdp': offer.sdp,
        },
      });

      print('✅ Call created successfully with ID: $_currentCallId');
      return _currentCallId!;
      
    } catch (e) {
      print('❌ Failed to create call: $e');
      _cleanup();
      rethrow;
    }
  }

  Future<void> answerCall(String callId) async {
    if (!_isInitialized) {
      throw Exception('WebRTC not initialized. Call initialize() first.');
    }

    try {
      print('📲 Answering call: $callId');
      
      _currentCallId = callId;
      _isInitiator = false;
      _hasReceivedAnswer = false;

      // Get call document
      final callDoc = _firestore.collection('calls').doc(callId);
      final callData = await callDoc.get();

      if (!callData.exists) throw Exception('Call not found');

      final data = callData.data()!;
      
      // Set remote description (offer)
      final offer = data['offer'];
      print('🎯 Setting remote description (offer)...');
      await _peerConnection!.setRemoteDescription(
        RTCSessionDescription(offer['sdp'], offer['type']),
      );

      // Create answer
      print('📝 Creating answer...');
      RTCSessionDescription answer = await _peerConnection!.createAnswer();
      await _peerConnection!.setLocalDescription(answer);

      // Update call document with answer
      await callDoc.update({
        'answer': {
          'type': answer.type,
          'sdp': answer.sdp,
        },
        'status': 'connected',
      });

      _listenForCallUpdates();
      print('✅ Call answered successfully');
      
    } catch (e) {
      print('❌ Failed to answer call: $e');
      _cleanup();
      rethrow;
    }
  }

  void _listenForCallUpdates() {
    if (_currentCallId == null) return;

    try {
      final callDoc = _firestore.collection('calls').doc(_currentCallId!);
      
      _callDocSubscription = callDoc.snapshots().listen(
        (snapshot) async {
          if (!snapshot.exists) return;

          final data = snapshot.data()!;
          
          if (_isInitiator && data['answer'] != null && !_hasReceivedAnswer) {
            try {
              // Caller receives answer
              final answer = data['answer'];
              print('📝 Received answer, setting remote description...');
              await _peerConnection!.setRemoteDescription(
                RTCSessionDescription(answer['sdp'], answer['type']),
              );
              _hasReceivedAnswer = true;
              print('✅ Answer processed successfully');
            } catch (e) {
              print('❌ Failed to process answer: $e');
            }
          }
          
          if (data['status'] == 'ended') {
            print('📵 Call ended remotely');
            _endCall();
          }
        },
        onError: (error) {
          print('❌ Error listening for call updates: $error');
        },
      );

      // Listen for ICE candidates
      _candidatesSubscription = callDoc
          .collection('candidates')
          .snapshots()
          .listen(
            (snapshot) {
              for (var change in snapshot.docChanges) {
                if (change.type == DocumentChangeType.added) {
                  try {
                    final data = change.doc.data()!;
                    final candidate = RTCIceCandidate(
                      data['candidate'],
                      data['sdpMid'],
                      data['sdpMLineIndex'],
                    );
                    _peerConnection!.addCandidate(candidate);
                    print('🧊 Added ICE candidate');
                  } catch (e) {
                    print('❌ Failed to add ICE candidate: $e');
                  }
                }
              }
            },
            onError: (error) {
              print('❌ Error listening for ICE candidates: $error');
            },
          );
          
    } catch (e) {
      print('❌ Failed to set up call listeners: $e');
    }
  }

Future<void> _addIceCandidate(RTCIceCandidate candidate) async {
    if (_currentCallId == null) return;

    try {
      final callDoc = _firestore.collection('calls').doc(_currentCallId!);
      await callDoc.collection('candidates').add({
        'candidate': candidate.candidate,
        'sdpMid': candidate.sdpMid,
        'sdpMLineIndex': candidate.sdpMLineIndex,
        'timestamp': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      print('❌ Failed to add ICE candidate to Firestore: $e');
    }
  }

  Future<void> endCall() async {
    try {
      if (_currentCallId != null) {
        final callDoc = _firestore.collection('calls').doc(_currentCallId!);
        await callDoc.update({'status': 'ended'});
      }
    } catch (e) {
      print('❌ Failed to update call status: $e');
    }

    _endCall();
  }

  Future<void>_endCall() async {
    print('📵 Ending call...');
    
    _callDocSubscription?.cancel();
    _candidatesSubscription?.cancel();
    await _cleanup();
    
    _currentCallId = null;
    _isInitiator = false;
    _hasReceivedAnswer = false;
    
    onCallEnded?.call();
    print('✅ Call ended');
  }

  Future<void> _cleanup() async {
    try {
      _peerConnection?.close();
      
      if (_localStream != null) {
        await _localStream!.dispose();
        _localStream = null;
      }
      
      if (_remoteStream != null) {
        await _remoteStream!.dispose();
        _remoteStream = null;
      }
    } catch (e) {
      print('❌ Error during cleanup: $e');
    }
  }

  Future<void> toggleMute() async {
    try {
      if (_localStream != null && _localStream!.getAudioTracks().isNotEmpty) {
        bool enabled = _localStream!.getAudioTracks().first.enabled;
        _localStream!.getAudioTracks().first.enabled = !enabled;
        print('🔇 Mute toggled: ${!enabled}');
      }
    } catch (e) {
      print('❌ Failed to toggle mute: $e');
    }
  }

  bool get isMuted {
    try {
      if (_localStream?.getAudioTracks().isNotEmpty == true) {
        return !_localStream!.getAudioTracks().first.enabled;
      }
    } catch (e) {
      print('❌ Error checking mute status: $e');
    }
    return false;
  }

  Future<void> dispose() async {
    print('🗑️ Disposing WebRTC service...');
    
    _endCall();
    await _cleanup();
    
    _isInitialized = false;
    print('✅ WebRTC service disposed');
  }

  // Re-initialize WebRTC for next call
  Future<void> reinitialize() async {
    await dispose();
    await initialize();
  }
}