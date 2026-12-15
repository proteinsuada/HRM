import 'package:flutter/material.dart';
import '../../../../core/theme/app_colors.dart';
import '../../models/home_data.dart';

typedef FeatureStyle = ({IconData icon, Color color, Color background});

FeatureStyle styleFor(HomeFeature feature) => switch (feature) {
  HomeFeature.attendance => (
    icon: Icons.fingerprint_rounded,
    color: AppColors.primary,
    background: AppColors.blueSoft,
  ),
  HomeFeature.schedule => (
    icon: Icons.calendar_month_rounded,
    color: AppColors.purple,
    background: AppColors.purpleSoft,
  ),
  HomeFeature.requests => (
    icon: Icons.description_outlined,
    color: AppColors.orange,
    background: AppColors.orangeSoft,
  ),
  HomeFeature.payroll => (
    icon: Icons.account_balance_wallet_outlined,
    color: AppColors.green,
    background: AppColors.greenSoft,
  ),
  HomeFeature.kpi => (
    icon: Icons.track_changes_rounded,
    color: AppColors.rose,
    background: AppColors.roseSoft,
  ),
  HomeFeature.training => (
    icon: Icons.school_outlined,
    color: AppColors.teal,
    background: AppColors.tealSoft,
  ),
  HomeFeature.profile => (
    icon: Icons.person_outline_rounded,
    color: AppColors.primary,
    background: AppColors.blueSoft,
  ),
  HomeFeature.notifications => (
    icon: Icons.campaign_outlined,
    color: AppColors.orange,
    background: AppColors.orangeSoft,
  ),
  HomeFeature.tasks => (
    icon: Icons.checklist_rounded,
    color: AppColors.green,
    background: AppColors.greenSoft,
  ),
  HomeFeature.regions => (
    icon: Icons.public_rounded,
    color: AppColors.purple,
    background: AppColors.purpleSoft,
  ),
  HomeFeature.stores => (
    icon: Icons.storefront_outlined,
    color: AppColors.orange,
    background: AppColors.orangeSoft,
  ),
  HomeFeature.employees => (
    icon: Icons.groups_outlined,
    color: AppColors.teal,
    background: AppColors.tealSoft,
  ),
  HomeFeature.assignShifts => (
    icon: Icons.edit_calendar_outlined,
    color: AppColors.primary,
    background: AppColors.blueSoft,
  ),
  HomeFeature.approvals => (
    icon: Icons.fact_check_outlined,
    color: AppColors.green,
    background: AppColors.greenSoft,
  ),
  HomeFeature.timesheets => (
    icon: Icons.calendar_today_outlined,
    color: AppColors.purple,
    background: AppColors.purpleSoft,
  ),
  HomeFeature.reports => (
    icon: Icons.bar_chart_rounded,
    color: AppColors.teal,
    background: AppColors.tealSoft,
  ),
  HomeFeature.closePayroll => (
    icon: Icons.lock_outline_rounded,
    color: AppColors.rose,
    background: AppColors.roseSoft,
  ),
};
