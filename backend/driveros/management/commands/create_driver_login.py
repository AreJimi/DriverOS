"""Create (or link) a driver login account.

The driver-facing API only authenticates accounts that are linked to a
``Driver`` profile. Signing in with a staff account, or with a user
that has no driver profile, fails with HTTP 403 and the code
``not_a_driver`` / ``staff_account``.

This command creates a login for a driver profile (or links an
existing user to one), so a usable account can be provisioned without
hand-editing the database.

Examples::

    # Create a new login for an existing driver profile.
    python manage.py create_driver_login --driver-ref D-DEV-001 \
        --username dev_driver

    # Create the driver profile and the login in one step (local/demo).
    python manage.py create_driver_login --username dev_driver \
        --driver-ref D-DEV-002 --city Tehran

    # Link an existing user to a driver profile and set a password.
    python manage.py create_driver_login --username dev_driver \
        --driver-ref D-DEV-001 --link-only
"""

from __future__ import annotations

import getpass

from django.contrib.auth import get_user_model
from django.core.management.base import BaseCommand, CommandError
from django.db import transaction

from driveros.models import AccountStatus, Driver

User = get_user_model()


class Command(BaseCommand):
    help = 'Create or link a driver login account that can sign in to the driver API.'

    def add_arguments(self, parser):
        parser.add_argument(
            '--username', required=True,
            help='Username (or the email to resolve) for the driver login.',
        )
        parser.add_argument(
            '--driver-ref',
            help='Driver profile reference to link. Omit with --create-driver '
                 'to create a new driver profile.',
        )
        parser.add_argument(
            '--email', default='', help='Email address for the account (optional).',
        )
        parser.add_argument(
            '--city', default='Tehran',
            help='City for a newly created driver profile (default: Tehran).',
        )
        parser.add_argument(
            '--create-driver', action='store_true',
            help='Create a new driver profile when --driver-ref does not exist.',
        )
        parser.add_argument(
            '--link-only', action='store_true',
            help='Only link an existing user; never create a user or profile.',
        )
        parser.add_argument(
            '--password', default='',
            help='Password. Omit to be prompted for it interactively.',
        )

    def _resolve_password(self, password: str) -> str:
        if password:
            return password
        return getpass.getpass('Password for the driver login: ')

    @transaction.atomic
    def handle(self, *args, **options):
        username = options['username'].strip()
        driver_ref = (options.get('driver_ref') or '').strip()
        link_only = options['link_only']
        create_driver = options['create_driver']

        if not username:
            raise CommandError('--username is required.')

        # 1. Resolve the driver profile.
        driver = None
        if driver_ref:
            driver = Driver.objects.filter(driver_ref=driver_ref).first()
            if driver is None:
                if not create_driver:
                    raise CommandError(
                        f'No driver profile with ref {driver_ref!r}. '
                        'Pass --create-driver to create it.'
                    )
                driver = Driver.objects.create(
                    driver_ref=driver_ref,
                    city=options['city'],
                    account_status=AccountStatus.ACTIVE,
                )
                self.stdout.write(self.style.SUCCESS(f'Created driver {driver.driver_ref}.'))
        else:
            raise CommandError('--driver-ref is required.')

        # 2. Resolve the user account.
        user = User.objects.filter(username__iexact=username).first()
        if user is None and '@' in username:
            user = User.objects.filter(email__iexact=username).first()

        created_user = False
        if user is None:
            if link_only:
                raise CommandError(
                    f'No user named {username!r} to link. '
                    'Drop --link-only to create the account.'
                )
            password = self._resolve_password(options['password'])
            if not password:
                raise CommandError('A password is required to create the account.')
            user = User.objects.create_user(
                username=username,
                email=options['email'],
                password=password,
            )
            created_user = True
            self.stdout.write(self.style.SUCCESS(f'Created user {user.username}.'))
        else:
            # An existing user may still need a usable password.
            password = self._resolve_password(options['password'])
            if password:
                user.set_password(password)
                if options['email']:
                    user.email = options['email']
                user.save(update_fields=['password', 'email'])

        # 3. Link the user to the driver profile (one-to-one).
        if driver.user_id is not None and driver.user_id != user.pk:
            raise CommandError(
                f'Driver {driver.driver_ref} is already linked to another user '
                f'(#{driver.user_id}). Unlink it first.'
            )
        if driver.user_id != user.pk:
            driver.user = user
            driver.save(update_fields=['user'])

        self.stdout.write(
            self.style.SUCCESS(
                f'Driver {driver.driver_ref} is linked to {user.username}. '
                f'They can now sign in with POST /api/v1/auth/login/.'
            )
        )
        if created_user:
            self.stdout.write('Store the password securely; it is not printed again.')
