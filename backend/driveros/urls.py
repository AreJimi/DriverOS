"""Versioned API routing (SKILL.md section 5.2): /api/v1/..."""

from django.urls import include, path
from rest_framework.routers import DefaultRouter

from driveros import auth_views, views

router = DefaultRouter()
router.register(r'drivers/me', views.DriverMeViewSet, basename='driver-me')
router.register(r'activity', views.DriverActivityViewSet, basename='driver-activity')
router.register(r'earnings', views.DriverEarningsViewSet, basename='driver-earnings')
router.register(r'segments', views.DriverSegmentViewSet, basename='driver-segments')
router.register(r'incentives', views.DriverIncentiveViewSet, basename='driver-incentives')
router.register(r'recommendations', views.DriverRecommendationViewSet, basename='driver-recommendations')
router.register(r'needs', views.DriverNeedViewSet, basename='driver-needs')
router.register(r'staff/incentives', views.StaffIncentiveViewSet, basename='staff-incentives')

urlpatterns = [
    path('v1/', include(router.urls)),
    path('v1/staff/drivers/', views.StaffDriversView.as_view(), name='staff-drivers'),
    path('v1/auth/login/', auth_views.LoginView.as_view(), name='login'),
    path('v1/auth/superapp/handoff/', auth_views.SuperappHandoffView.as_view(), name='superapp-handoff'),
    path('v1/auth/superapp/exchange/', auth_views.SuperappExchangeView.as_view(), name='superapp-exchange'),
]
