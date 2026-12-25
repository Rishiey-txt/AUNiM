import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme.dart';
import '../../core/widgets/brand.dart';
import '../../core/widgets/common.dart';
import '../../core/widgets/liquid_glass.dart';

/// Profile selection (reference screen 2): the same app runs as a patient device or a caregiver console.
class RolePage extends StatelessWidget {
  const RolePage({super.key});

  @override
  Widget build(BuildContext context) {
    final cards = [
      _RoleCard(
        icon: Icons.elderly_rounded,
        color: AppColors.orange,
        title: 'Patient',
        body: 'Simple and calm\nvoice-first experience',
        cta: 'Continue as Patient',
        onTap: () => context.go('/pair'),
      ),
      _RoleCard(
        icon: Icons.volunteer_activism_rounded,
        color: AppColors.blue,
        title: 'Caregiver',
        body: 'Manage schedules,\nmemories and care',
        cta: 'Continue as Caregiver',
        onTap: () => context.go('/login'),
      ),
    ];
    return Scaffold(
      appBar: LiquidGlassAppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/'),
        ),
        title: const Wordmark(size: 18),
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: MaxWidth(
          max: 760,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Text(
                'Welcome to AUNiM',
                style: context.text.headlineMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                'Choose your profile to continue',
                style: context.text.bodyLarge?.copyWith(color: context.inkSoft),
              ),
              const SizedBox(height: 28),
              LayoutBuilder(
                builder: (_, c) => c.maxWidth > 560
                    ? Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: cards[0]),
                          const SizedBox(width: 18),
                          Expanded(child: cards[1]),
                        ],
                      )
                    : Column(
                        children: [
                          cards[0],
                          const SizedBox(height: 16),
                          cards[1],
                        ],
                      ),
              ),
              const SizedBox(height: 24),
              Text(
                'A patient device is set up once by a caregiver with a pairing code.\nNo password is needed on it.',
                textAlign: TextAlign.center,
                style: context.text.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({
    required this.icon,
    required this.color,
    required this.title,
    required this.body,
    required this.cta,
    required this.onTap,
  });
  final IconData icon;
  final Color color;
  final String title;
  final String body;
  final String cta;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      color: context.tint,
      onTap: onTap,
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Container(
            width: 120,
            height: 120,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: color.withValues(alpha: 0.14),
            ),
            child: Icon(icon, size: 64, color: color),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            style: context.text.headlineSmall?.copyWith(
              color: context.accentText,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            body,
            textAlign: TextAlign.center,
            style: context.text.bodyMedium?.copyWith(color: context.inkSoft),
          ),
          const SizedBox(height: 18),
          SizedBox(
            width: double.infinity,
            child: FilledButton(onPressed: onTap, child: Text(cta)),
          ),
        ],
      ),
    );
  }
}
