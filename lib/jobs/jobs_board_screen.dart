import 'package:flutter/material.dart';
import 'package:lgu_one/jobs/jobs_swiper.dart';

/// All open jobs and internships as a list, opened from the daily jobs
/// notification.
class JobsBoardScreen extends StatelessWidget {
  const JobsBoardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Jobs and Internships')),
      body: const SingleChildScrollView(
        padding: EdgeInsets.all(12),
        child: JobsSwiper(grid: true),
      ),
    );
  }
}
