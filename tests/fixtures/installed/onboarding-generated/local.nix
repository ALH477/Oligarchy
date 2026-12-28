# SPDX-FileCopyrightText: 2026 DeMoD LLC
# SPDX-License-Identifier: BSD-3-Clause
{ pkgs, ... }:
{
  networking.hostName = "renamed";
  custom.user.fullName = "Maria Changed";
  custom.user.email = "maria@example.com";
  custom.user.sshAuthorizedKeys = [ "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOnboardingTestKey maria@example.com" ];
  custom.locale.timeZone = "Asia/Tokyo";
  custom.locale.language = "en-GB";
  custom.locale.glibcLocale = "en_GB.UTF-8";
  custom.locale.keyboard.layout = "gb";
  custom.locale.keyboard.variant = "";
  custom.platform.gpu = "intel";
  custom.demod.enable = true;
  custom.screensaver.enable = true;
  environment.systemPackages = with pkgs; [ htop ];
}
