"""Read-only models for the imported management dataset.

Everything the xlsx says about a driver is stored as one JSON document
so the dataset can evolve without a migration for every new column;
the import command is the single writer.
"""

from django.db import models


class DriverSnapshot(models.Model):
    """One driver's record from the management dataset, as JSON.

    ``data`` keeps the compact field names used by the presentation
    dashboard (``id``, ``city``, ``risk``, ``score`` ...) so the same
    payload feeds the dashboard and the mobile app without translation.
    """

    driver_id = models.BigIntegerField(
        unique=True,
        db_index=True,
        help_text="Driver ID from the dataset (the dashboard's 'id').",
    )
    data = models.JSONField(help_text='Full per-driver dataset document.')
    source_file = models.CharField(max_length=255, blank=True, default='')
    imported_at = models.DateTimeField(auto_now=True)

    class Meta:
        verbose_name = 'driver snapshot'
        verbose_name_plural = 'driver snapshots'
        ordering = ['driver_id']

    def __str__(self) -> str:
        return f'DriverSnapshot({self.driver_id})'