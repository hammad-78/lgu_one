import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:carousel_slider/carousel_slider.dart';

import 'package:skeletonizer/skeletonizer.dart';
import '../utils/app_cached_image.dart';
import 'news_model.dart';
import 'news_detail_screen.dart';

class NewsCarousel extends StatefulWidget {
  /// Carousel height. The defaults keep the original mobile look.
  final double height;
  final double viewportFraction;
  final bool enlargeCenterPage;

  /// Raise this to restart the live stream after a pull-to-refresh.
  final int refreshCount;

  const NewsCarousel({
    super.key,
    this.height = 200,
    this.viewportFraction = 0.9,
    this.enlargeCenterPage = true,
    this.refreshCount = 0,
  });

  /// The posts shown, for a screen that reloads them.
  static Query<Map<String, dynamic>> get query =>
      FirebaseFirestore.instance.collection('news');

  @override
  State<NewsCarousel> createState() => _NewsCarouselState();
}

class _NewsCarouselState extends State<NewsCarousel> {
  final ValueNotifier<int> _currentIndex = ValueNotifier(0);
  final CarouselSliderController _carouselController =
      CarouselSliderController();
  late Stream<QuerySnapshot> _newsStream = NewsCarousel.query.snapshots();

  @override
  void didUpdateWidget(NewsCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshCount != widget.refreshCount) {
      _newsStream = NewsCarousel.query.snapshots();
    }
  }

  @override
  void dispose() {
    _currentIndex.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: _newsStream,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          final errorStr = snapshot.error.toString();
          final isPermission =
              errorStr.contains('permission-denied') ||
              errorStr.contains('PERMISSION_DENIED');
          return Container(
            height: widget.height,
            margin: const EdgeInsets.symmetric(horizontal: 16),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.red.withValues(alpha: 0.05),
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.red.withValues(alpha: 0.3)),
            ),
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.error_outline,
                    color: Colors.red.shade400,
                    size: 28,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    isPermission
                        ? "Firestore Permission Denied"
                        : "Error loading news",
                    style: TextStyle(
                      color: Colors.red.shade400,
                      fontWeight: FontWeight.bold,
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    isPermission
                        ? "Please update Firestore rules in Firebase Console"
                        : errorStr,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: Colors.grey.shade700, fontSize: 11),
                  ),
                ],
              ),
            ),
          );
        }

        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return _buildSkeletonCarousel(context);
        }

        final docs = snapshot.data?.docs ?? [];

        if (docs.isEmpty) {
          return Container(
            height: widget.height,
            margin: const EdgeInsets.symmetric(horizontal: 16),
            decoration: BoxDecoration(
              color: Theme.of(context).brightness == Brightness.dark
                  ? const Color(0xFF0B3D2E)
                  : Colors.white,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: Colors.green.withValues(alpha: 0.2)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 8,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Center(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    Icons.newspaper_outlined,
                    size: 44,
                    color: Colors.grey.shade400,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    "No news available at the moment",
                    style: TextStyle(
                      color: Colors.grey.shade600,
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        final newsList = docs
            .map((doc) => NewsModel.fromDocument(doc))
            .toList();

        // Sort by createdAt descending in memory safely
        newsList.sort((a, b) {
          final aTime = a.createdAt;
          final bTime = b.createdAt;
          if (aTime is Timestamp && bTime is Timestamp) {
            return bTime.compareTo(aTime);
          }
          return 0;
        });

        // Prevent index out of bounds if items count changes
        if (_currentIndex.value >= newsList.length) {
          _currentIndex.value = 0;
        }

        // Proactively pre-cache carousel images into disk & memory cache
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            AppImageCache.precache(context, newsList.map((n) => n.image));
          }
        });

        return Column(
          children: [
            // 🔥 CAROUSEL
            CarouselSlider(
              carouselController: _carouselController,
              options: CarouselOptions(
                height: widget.height,
                initialPage: _currentIndex.value,
                autoPlay: newsList.length > 1,
                autoPlayInterval: const Duration(seconds: 3),
                enlargeCenterPage: widget.enlargeCenterPage,
                viewportFraction: widget.viewportFraction,
                onPageChanged: (index, reason) {
                  _currentIndex.value = index;
                },
              ),
              items: newsList.map((news) {
                return GestureDetector(
                  onTap: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => NewsDetailScreen(news: news),
                      ),
                    );
                  },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: Stack(
                      children: [
                        // 🔹 IMAGE (cached disk/memory + skeleton loader)
                        Positioned.fill(
                          child: AppCachedImage(
                            imageUrl: news.image,
                            fit: BoxFit.cover,
                            memCacheWidth: 800,
                            memCacheHeight: 450,
                          ),
                        ),

                        // 🔹 EDGE DARKNESS (vignette only)
                        Positioned.fill(
                          child: Container(
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: [
                                  Colors.black.withValues(alpha: 0.35),
                                  Colors.transparent,
                                  Colors.transparent,
                                  Colors.black.withValues(alpha: 0.45),
                                ],
                                stops: const [0.0, 0.3, 0.7, 1.0],
                              ),
                            ),
                          ),
                        ),

                        // 🔹 TOP ROW (Type + Date)
                        Positioned(
                          top: 12,
                          left: 12,
                          right: 12,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              // Type
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.green,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  news.type,
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                  ),
                                ),
                              ),

                              // Date
                              Text(
                                news.date,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ],
                          ),
                        ),

                        // 🔹 TITLE (Bottom Left)
                        Positioned(
                          bottom: 15,
                          left: 15,
                          right: 15,
                          child: Text(
                            news.title,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 17,
                              fontWeight: FontWeight.bold,
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),

            const SizedBox(height: 10),

            // 🔥 DOT INDICATORS
            ValueListenableBuilder<int>(
              valueListenable: _currentIndex,
              builder: (context, currentIndex, _) {
                return Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: newsList.asMap().entries.map((entry) {
                    int index = entry.key;

                    return AnimatedContainer(
                      duration: const Duration(milliseconds: 300),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      height: 8,
                      width: currentIndex == index ? 20 : 8,
                      decoration: BoxDecoration(
                        color: currentIndex == index
                            ? Colors.green
                            : Colors.grey.shade400,
                        borderRadius: BorderRadius.circular(20),
                      ),
                    );
                  }).toList(),
                );
              },
            ),
          ],
        );
      },
    );
  }

  Widget _buildSkeletonCarousel(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseColor = isDark ? const Color(0xFF0F382A) : Colors.grey.shade300;
    final highlightColor = isDark
        ? const Color(0xFF1E5240)
        : Colors.grey.shade100;

    return Skeletonizer(
      enabled: true,
      containersColor: baseColor,
      effect: ShimmerEffect(
        baseColor: baseColor,
        highlightColor: highlightColor,
        duration: const Duration(milliseconds: 1200),
      ),
      child: Container(
        height: widget.height,
        margin: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          color: baseColor,
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Bone.button(
                    width: 75,
                    height: 24,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  Bone.button(
                    width: 65,
                    height: 24,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ],
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Bone.text(words: 4, fontSize: 16),
                  const SizedBox(height: 6),
                  Bone.text(words: 8, fontSize: 12),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
