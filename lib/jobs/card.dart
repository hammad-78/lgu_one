import 'dart:ui';

import 'package:flutter/material.dart';
import 'model.dart';
import 'package:url_launcher/url_launcher.dart';
import '../utils/app_cached_image.dart';

class JobCard extends StatefulWidget {
  final Job job;

  const JobCard({super.key, required this.job});

  @override
  State<JobCard> createState() => _JobCardState();
}

class _JobCardState extends State<JobCard> {
  bool _showInfo = false;

  Job get job => widget.job;

  void _toggleInfo() => setState(() => _showInfo = !_showInfo);

  Future<void> openLink(BuildContext context) async {
    if (job.link.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text("No apply link provided")));
      return;
    }
    try {
      final String formattedLink = job.link.startsWith('http')
          ? job.link
          : 'https://${job.link}';
      final Uri url = Uri.parse(formattedLink);
      if (!await launchUrl(url, mode: LaunchMode.externalApplication)) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Could not open link: ${job.link}")),
          );
        }
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Invalid link format: ${job.link}")),
        );
      }
    }
  }

  void _showImagePreview(BuildContext context) {
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'Job image preview',
      barrierColor: Colors.black.withValues(alpha: 0.88),
      transitionDuration: const Duration(milliseconds: 280),
      pageBuilder: (context, animation, secondaryAnimation) {
        return Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.all(16),
          child: Stack(
            alignment: Alignment.topRight,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: MediaQuery.sizeOf(context).width - 32,
                  maxHeight: MediaQuery.sizeOf(context).height - 80,
                ),
                child: InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 4,
                  child: AppCachedImage(
                    imageUrl: job.image,
                    fit: BoxFit.contain,
                    memCacheWidth: 1600,
                    memCacheHeight: 2000,
                    errorWidget: const Icon(
                      Icons.broken_image_outlined,
                      size: 64,
                      color: Colors.white70,
                    ),
                  ),
                ),
              ),
              Material(
                color: Colors.black54,
                shape: const CircleBorder(),
                child: IconButton(
                  tooltip: 'Close image preview',
                  icon: const Icon(Icons.close, color: Colors.white),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ],
          ),
        );
      },
      transitionBuilder: (context, animation, secondaryAnimation, child) {
        final curvedAnimation = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );

        return FadeTransition(
          opacity: curvedAnimation,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.92, end: 1).animate(curvedAnimation),
            child: child,
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return GestureDetector(
      onTap: () => openLink(context),
      child: Card(
        margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Stack(
          children: [
            /// Image (tap to preview full size)
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _showImagePreview(context),
                  child: AppCachedImage(
                    imageUrl: job.image,
                    fit: BoxFit.cover,
                    memCacheWidth: 800,
                    memCacheHeight: 1000,
                    errorWidget: Container(
                      color: Colors.grey.shade800,
                      child: const Center(
                        child: Icon(
                          Icons.work_outline,
                          size: 44,
                          color: Colors.white54,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

            /// Gradient Overlay
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    gradient: LinearGradient(
                      colors: [
                        Colors.black.withValues(alpha: 0.3),
                        Colors.transparent,
                        Colors.black.withValues(alpha: 0.85),
                      ],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                ),
              ),
            ),

            /// Content
            Positioned(
              bottom: 16,
              left: 16,
              right: 16,
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    /// Title
                    Text(
                      job.title,
                      style: theme.textTheme.headlineMedium?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),

                    const SizedBox(height: 12),

                    /// Apply Button
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        style: isDark
                            ? ElevatedButton.styleFrom(
                                backgroundColor: theme.cardTheme.color,
                                foregroundColor: Colors.white,
                                side: BorderSide(
                                  color: theme.colorScheme.primary.withValues(
                                    alpha: 0.3,
                                  ),
                                  width: 1,
                                ),
                              )
                            : null,
                        onPressed: () => openLink(context),
                        child: const Text("Apply Now"),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            /// Transparent info overlay
            Positioned.fill(
              child: IgnorePointer(
                ignoring: !_showInfo,
                child: AnimatedOpacity(
                  opacity: _showInfo ? 1 : 0,
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOut,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _toggleInfo,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: BackdropFilter(
                        filter: ImageFilter.blur(sigmaX: 4, sigmaY: 4),
                        child: Container(
                          color: Colors.black.withValues(alpha: 0.45),
                          alignment: Alignment.center,
                          padding: const EdgeInsets.fromLTRB(16, 60, 16, 16),
                          child: GestureDetector(
                            // Taps inside the box must not close the overlay.
                            onTap: () {},
                            child: _buildInfoBox(theme, isDark),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),

            /// Info / close toggle (top-left)
            Positioned(
              top: 10,
              left: 10,
              child: Material(
                color: Colors.black.withValues(alpha: 0.45),
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: _toggleInfo,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      child: Icon(
                        _showInfo ? Icons.close : Icons.info_outline,
                        key: ValueKey(_showInfo),
                        size: 20,
                        color: Colors.white,
                        semanticLabel: _showInfo
                            ? 'Hide job details'
                            : 'Show job details',
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfoBox(ThemeData theme, bool isDark) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.35),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            job.title,
            style: theme.textTheme.headlineMedium?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.bold,
            ),
          ),
          if (job.description.isNotEmpty) ...[
            const SizedBox(height: 8),
            Flexible(
              child: SingleChildScrollView(
                child: Text(
                  job.description,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: Colors.white.withValues(alpha: 0.85),
                    height: 1.4,
                  ),
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton(
              style: isDark
                  ? ElevatedButton.styleFrom(
                      backgroundColor: theme.cardTheme.color,
                      foregroundColor: Colors.white,
                      side: BorderSide(
                        color: theme.colorScheme.primary.withValues(alpha: 0.3),
                        width: 1,
                      ),
                    )
                  : null,
              onPressed: () => openLink(context),
              child: const Text("Apply Now"),
            ),
          ),
        ],
      ),
    );
  }
}
