import 'package:flutter/material.dart';
import 'package:lgu_one/jobs/jobs_swiper.dart';
import 'package:lgu_one/utils/pull_to_refresh.dart';

/// All open jobs and internships as a list, opened from the daily jobs
/// notification.
class JobsBoardScreen extends StatefulWidget {
  const JobsBoardScreen({super.key});

  @override
  State<JobsBoardScreen> createState() => _JobsBoardScreenState();
}

class _JobsBoardScreenState extends State<JobsBoardScreen> {
  int _refreshCount = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Jobs and Internships')),
      body: PullToRefresh(
        fetch: () => fetchFresh(JobsSwiper.query),
        onRefreshed: () => setState(() => _refreshCount++),
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(12),
          child: JobsSwiper(grid: true, refreshCount: _refreshCount),
        ),
      ),
    );
  }
}
