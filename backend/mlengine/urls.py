"""URLconf for the ML engine (mounted under /api/ml/)."""

from django.urls import path

from . import views

urlpatterns = [
    path('status/', views.MLStatusView.as_view(), name='ml-status'),
    path('train/', views.TrainView.as_view(), name='ml-train'),
    path('features/', views.FeaturePreviewView.as_view(), name='ml-features'),
    path('models/', views.ModelListView.as_view(), name='ml-models'),
    path('models/<int:version_id>/rollback/', views.ModelRollbackView.as_view(), name='ml-model-rollback'),
    path('scores/', views.ScoresView.as_view(), name='ml-scores'),
    path('simulate/', views.SimulateView.as_view(), name='ml-simulate'),
    path('simulations/', views.SimulationListView.as_view(), name='ml-simulations'),
    path('simulations/<int:run_id>/', views.SimulationDetailView.as_view(), name='ml-simulation-detail'),
    path('simulations/<int:run_id>/rollback/', views.SimulationRollbackView.as_view(), name='ml-simulation-rollback'),
    path('agents/', views.AgentsView.as_view(), name='ml-agents'),
    path('driver-audit/', views.DriverAuditView.as_view(), name='ml-driver-audit'),
    path('fleet-offers/', views.FleetOffersView.as_view(), name='ml-fleet-offers'),
    path('agent/select-offer/', views.AgentSelectOfferView.as_view(), name='ml-agent-select-offer'),
]
