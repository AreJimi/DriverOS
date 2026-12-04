"""URLconf for the fleet snapshot API (mounted under /api/fleet/)."""

from django.urls import path

from . import views

urlpatterns = [
    path('snapshots/', views.SnapshotListView.as_view(), name='fleet-snapshots'),
    path('snapshots/<int:driver_id>/', views.SnapshotDetailView.as_view(), name='fleet-snapshot-detail'),
    path('stats/', views.SnapshotStatsView.as_view(), name='fleet-stats'),
]