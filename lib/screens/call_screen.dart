import 'package:flutter/material.dart';
import 'package:testvoip2/screens/home_screen.dart';
import 'dart:async';
import '../services/webrtc_service.dart';

class CallScreen extends StatefulWidget {
  final String callId;
  final bool isIncoming;
  final String? targetUserName;

  const CallScreen({
    super.key,
    required this.callId,
    required this.isIncoming,
    this.targetUserName,
  });

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  final WebRTCService _webrtcService = WebRTCService();
  
  String _callStatus = 'Connecting...';
  bool _isMuted = false;
  bool _isCallConnected = false;
  
  Timer? _callTimer;
  Duration _callDuration = Duration.zero;

  @override
  void initState() {
    super.initState();
    _initializeCall();
  }

  Future<void> _initializeCall() async {
    // Set up callbacks
    _webrtcService.onRemoteStream = (stream) {
      setState(() {
        _callStatus = 'Connected';
        _isCallConnected = true;
      });
      _startCallTimer();
    };

    _webrtcService.onCallEnded = () {
      _endCall();
    };

    _webrtcService.onCallStateChanged = (state) {
      setState(() {
        _callStatus = _getCallStatusFromState(state);
      });
    };

    try {
      if (widget.isIncoming) {
        setState(() {
          _callStatus = 'Answering call...';
        });
        await _webrtcService.answerCall(widget.callId);
      } else {
        setState(() {
          _callStatus = 'Calling ${widget.targetUserName ?? 'User'}...';
        });
      }
    } catch (e) {
      setState(() {
        _callStatus = 'Call failed: $e';
      });
      Future.delayed(const Duration(seconds: 2), _endCall);
    }
  }

  String _getCallStatusFromState(String state) {
    switch (state) {
      case 'RTCPeerConnectionStateConnecting':
        return 'Connecting...';
      case 'RTCPeerConnectionStateConnected':
        return 'Connected';
      case 'RTCPeerConnectionStateDisconnected':
        return 'Disconnected';
      case 'RTCPeerConnectionStateFailed':
        return 'Call failed';
      case 'RTCPeerConnectionStateClosed':
        return 'Call ended';
      default:
        return 'Connecting...';
    }
  }

  void _startCallTimer() {
    _callTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() {
        _callDuration = Duration(seconds: _callDuration.inSeconds + 1);
      });
    });
  }

  String _formatCallDuration(Duration duration) {
    String twoDigits(int n) => n.toString().padLeft(2, '0');
    final hours = twoDigits(duration.inHours);
    final minutes = twoDigits(duration.inMinutes.remainder(60));
    final seconds = twoDigits(duration.inSeconds.remainder(60));
    
    if (duration.inHours > 0) {
      return '$hours:$minutes:$seconds';
    } else {
      return '$minutes:$seconds';
    }
  }

  Future<void> _toggleMute() async {
    await _webrtcService.toggleMute();
    setState(() {
      _isMuted = _webrtcService.isMuted;
    });
  }

  Future<void> _endCall() async {
    _callTimer?.cancel();
    await _webrtcService.endCall();
    
    if (mounted) {
      Navigator.pushReplacement(context, (MaterialPageRoute(builder: (_) =>  HomeScreen())));
    }
  }

  @override
  void dispose() {
    _callTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey.shade900,
      body: SafeArea(
        child: Column(
          children: [
            // Header with call info
            Expanded(
              flex: 2,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    // Avatar
                    Container(
                      width: 120,
                      height: 120,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.grey.shade300,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.3),
                            blurRadius: 10,
                            spreadRadius: 2,
                          ),
                        ],
                      ),
                      child: const Icon(
                        Icons.person,
                        size: 60,
                        color: Colors.grey,
                      ),
                    ),
                    const SizedBox(height: 24),
                    
                    // User name
                    Text(
                      widget.targetUserName ?? 'Unknown User',
                      style: const TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w300,
                        color: Colors.white,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    
                    // Call status
                    Text(
                      _callStatus,
                      style: TextStyle(
                        fontSize: 16,
                        color: Colors.grey.shade400,
                      ),
                      textAlign: TextAlign.center,
                    ),
                    
                    // Call duration (only show when connected)
                    if (_isCallConnected) ...[
                      const SizedBox(height: 8),
                      Text(
                        _formatCallDuration(_callDuration),
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w500,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            
            // Audio visualization placeholder
            Expanded(
              flex: 1,
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 32),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.3),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Center(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.graphic_eq,
                        size: 48,
                        color: Colors.white54,
                      ),
                      SizedBox(height: 8),
                      Text(
                        'Audio Only Call',
                        style: TextStyle(
                          color: Colors.white54,
                          fontSize: 16,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            
            // Control buttons
            Expanded(
              flex: 1,
              child: Container(
                padding: const EdgeInsets.all(32),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [
                    // Mute button
                    CallControlButton(
                      icon: _isMuted ? Icons.mic_off : Icons.mic,
                      backgroundColor: _isMuted ? Colors.red : Colors.grey.shade700,
                      onPressed: _toggleMute,
                      size: 60,
                    ),
                    
                    // End call button
                    CallControlButton(
                      icon: Icons.call_end,
                      backgroundColor: Colors.red,
                      onPressed: _endCall,
                      size: 70,
                    ),
                    
                    // Speaker button (placeholder)
                    CallControlButton(
                      icon: Icons.volume_up,
                      backgroundColor: Colors.grey.shade700,
                      onPressed: () {
                        // TODO: Implement speaker toggle
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Speaker toggle not implemented')),
                        );
                      },
                      size: 60,
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class CallControlButton extends StatelessWidget {
  final IconData icon;
  final Color backgroundColor;
  final VoidCallback onPressed;
  final double size;

  const CallControlButton({
    Key? key,
    required this.icon,
    required this.backgroundColor,
    required this.onPressed,
    this.size = 60,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: backgroundColor,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.3),
            blurRadius: 8,
            spreadRadius: 1,
          ),
        ],
      ),
      child: IconButton(
        icon: Icon(
          icon,
          color: Colors.white,
          size: size * 0.4,
        ),
        onPressed: onPressed,
      ),
    );
  }
}