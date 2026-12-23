import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../localization/app_strings.dart';
import '../../theme/app_theme.dart';

class NavigatorProgressStepper extends StatelessWidget {
  final String currentStep;
  final int readinessScore;
  final int missingCount;

  const NavigatorProgressStepper({
    super.key,
    required this.currentStep,
    required this.readinessScore,
    required this.missingCount,
  });

  static const _steps = [
    ('intent_discovery', 'Need'),
    ('details_check', 'Details'),
    ('checklist_sources', 'Docs'),
    ('mock_summary', 'Summary'),
  ];

  int _stepIndex() {
    for (int i = 0; i < _steps.length; i++) {
      if (_steps[i].$1 == currentStep) return i;
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final activeIdx = _stepIndex();
    final progressColor = readinessScore >= 85
        ? AppColors.success
        : (readinessScore >= 50 ? AppColors.accent : AppColors.warning);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: const Border(bottom: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              for (int i = 0; i < _steps.length; i++) ...[
                Expanded(
                  child: Column(
                    children: [
                      Row(
                        children: [
                          Container(
                            width: 20,
                            height: 20,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: i <= activeIdx ? AppColors.accent : AppColors.surfaceRaised,
                              border: Border.all(
                                color: i <= activeIdx ? AppColors.accent : AppColors.border,
                              ),
                            ),
                            child: Center(
                              child: i < activeIdx
                                  ? const Icon(Icons.check_rounded, size: 12, color: Colors.white)
                                  : Text(
                                      '${i + 1}',
                                      style: GoogleFonts.inter(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: i <= activeIdx ? Colors.white : AppColors.textMuted,
                                      ),
                                    ),
                            ),
                          ),
                          if (i < _steps.length - 1)
                            Expanded(
                              child: Container(
                                height: 2,
                                color: i < activeIdx ? AppColors.accent : AppColors.border,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          tr(_steps[i].$2),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 10,
                            fontWeight: i == activeIdx ? FontWeight.bold : FontWeight.w500,
                            color: i <= activeIdx ? AppColors.accentDark : AppColors.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: readinessScore / 100.0,
                    minHeight: 6,
                    backgroundColor: AppColors.surfaceRaised,
                    valueColor: AlwaysStoppedAnimation<Color>(progressColor),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '${tr("Readiness")}: $readinessScore%',
                style: GoogleFonts.inter(
                  color: progressColor,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (missingCount > 0) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    '$missingCount ${tr("Missing")}',
                    style: GoogleFonts.inter(
                      color: AppColors.warning,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}
