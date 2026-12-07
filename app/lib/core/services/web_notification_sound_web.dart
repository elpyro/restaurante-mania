import 'dart:js_interop';

@JS('globalThis')
external JSObject get _global;

Future<void> playWebNotificationTone(String tone) async {
  try {
    final freq = switch (tone) {
      'chime' => 880,
      'bell' => 740,
      'double' => 660,
      'soft' => 520,
      'ring' => 990,
      'triple' => 700,
      'pulse' => 600,
      'alarm' => 440,
      _ => 784,
    };
    final js = '''
      (function(){
        try {
          var C = window.AudioContext || window.webkitAudioContext;
          if(!C) return;
          var ctx = new C();
          var osc = ctx.createOscillator();
          var gain = ctx.createGain();
          osc.type='sine';
          osc.frequency.value=$freq;
          osc.connect(gain); gain.connect(ctx.destination);
          var now=ctx.currentTime;
          gain.gain.setValueAtTime(0.0001, now);
          gain.gain.exponentialRampToValueAtTime(0.18, now+0.02);
          gain.gain.exponentialRampToValueAtTime(0.0001, now+0.35);
          osc.start(now); osc.stop(now+0.36);
          setTimeout(function(){ try{ctx.close();}catch(e){} }, 600);
        } catch(e) {}
      })();
    ''';
    _eval(js.toJS);
  } catch (_) {
    // Browser may block audio before user interaction.
  }
}

@JS('eval')
external void _eval(JSAny? code);
