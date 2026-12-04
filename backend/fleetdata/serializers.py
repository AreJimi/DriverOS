"""Serializers for the fleet snapshot API."""

from rest_framework import serializers

from .models import DriverSnapshot


class DriverSnapshotSerializer(serializers.ModelSerializer):
    """Expose the dataset document as-is (compact dashboard field names)."""

    class Meta:
        model = DriverSnapshot
        fields = ['driver_id', 'data', 'source_file', 'imported_at']
        read_only_fields = fields


class SnapshotCatalogSerializer(serializers.Serializer):
    """Small listing entry: enough to enumerate and find drivers cheaply."""

    driver_id = serializers.IntegerField(read_only=True)
    city = serializers.CharField(read_only=True)
    risk = serializers.CharField(read_only=True)
    churn_state = serializers.CharField(read_only=True)
    activity_stage = serializers.CharField(read_only=True)
    score = serializers.IntegerField(read_only=True)
    days_since_last_trip = serializers.IntegerField(allow_null=True, read_only=True)
    segment = serializers.CharField(read_only=True)
    main_need = serializers.CharField(allow_null=True, read_only=True)
    rides_last_30d = serializers.IntegerField(allow_null=True, read_only=True)
    prev_rides_30d = serializers.IntegerField(allow_null=True, read_only=True)
    commission_monthly = serializers.IntegerField(allow_null=True, read_only=True)
    days_to_churn_line = serializers.IntegerField(allow_null=True, read_only=True)
    data_quality = serializers.CharField(allow_null=True, read_only=True)
    source_file = serializers.CharField(read_only=True)
    imported_at = serializers.DateTimeField(read_only=True)