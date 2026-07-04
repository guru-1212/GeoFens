import 'package:flutter/material.dart';

import '../../widgets/glass.dart';
import '../../widgets/ui_kit.dart';

/// Shared scaffold for simple content pages.
class _InfoScaffold extends StatelessWidget {
  const _InfoScaffold({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: AuroraBackground(
        child: ListView(padding: const EdgeInsets.all(16), children: children),
      ),
    );
  }
}

/// Steps to keep background clock-in reliable on aggressive OEMs.
class BatteryGuideScreen extends StatelessWidget {
  const BatteryGuideScreen({super.key});

  @override
  Widget build(BuildContext context) {
    const steps = [
      (
        'Allow background location',
        'Set Location permission to "Allow all the time" so GeoFens can detect arrivals while closed.'
      ),
      (
        'Disable battery optimization',
        'Exempt GeoFens from battery optimization so Android does not sleep its geofence receiver.'
      ),
      (
        'Enable auto-start (Xiaomi / Oppo / Vivo)',
        'On these brands, turn on Autostart and lock the app in Recents so it survives reboots.'
      ),
      (
        'Turn off battery saver',
        'Battery saver delays background events — keep it off during work hours.'
      ),
    ];
    return _InfoScaffold(
      title: 'Battery & reliability',
      children: [
        GlassCard(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: const [
              Icon(Icons.info_outline_rounded, color: Color(0xFFE8A012)),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Automatic clock-in relies on the OS. These steps keep it '
                  'reliable — especially on non-stock Android.',
                  style: TextStyle(fontSize: 12.5),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (var i = 0; i < steps.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: GlassCard(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 15,
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    child: Text('${i + 1}',
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.w700)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(steps[i].$1,
                            style: const TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 3),
                        Text(steps[i].$2,
                            style: TextStyle(
                                fontSize: 12.5,
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class PrivacyScreen extends StatelessWidget {
  const PrivacyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return _InfoScaffold(
      title: 'Privacy',
      children: const [
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              MicroLabel('How your location is used'),
              SizedBox(height: 10),
              Text(
                'GeoFens uses your location only to detect when you enter or '
                'leave the places you set up. It records the time of those '
                'crossings to calculate your hours.\n\n'
                'Your continuous movements are not tracked or stored. Location '
                'data stays tied to your account and is never sold.',
                style: TextStyle(height: 1.5),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class AboutScreen extends StatelessWidget {
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return _InfoScaffold(
      title: 'About',
      children: [
        GlassCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              const CategoryAvatar(
                  icon: Icons.location_on_rounded,
                  color: Color(0xFF2962FF),
                  size: 60),
              const SizedBox(height: 14),
              Text('GeoFens',
                  style: Theme.of(context)
                      .textTheme
                      .titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              Text('Version 1.0.0 · UI preview build',
                  style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant)),
              const SizedBox(height: 12),
              const Text(
                'Geofencing attendance & time tracking.\nBy Inspire Infosol.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class FeedbackScreen extends StatefulWidget {
  const FeedbackScreen({super.key});

  @override
  State<FeedbackScreen> createState() => _FeedbackScreenState();
}

class _FeedbackScreenState extends State<FeedbackScreen> {
  final _controller = TextEditingController();
  int _rating = 0;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _InfoScaffold(
      title: 'Feedback',
      children: [
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const MicroLabel('How is GeoFens working for you?'),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 1; i <= 5; i++)
                    IconButton(
                      onPressed: () => setState(() => _rating = i),
                      icon: Icon(
                        i <= _rating ? Icons.star_rounded : Icons.star_border_rounded,
                        color: const Color(0xFFE8A012),
                        size: 34,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _controller,
                maxLines: 4,
                decoration: const InputDecoration(
                  labelText: 'Tell us more (optional)',
                  alignLabelWithHint: true,
                ),
              ),
              const SizedBox(height: 14),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(context);
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Thanks for your feedback!')),
                    );
                  },
                  icon: const Icon(Icons.send_rounded),
                  label: const Text('Send feedback'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
