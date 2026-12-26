<?php
// root darf sich ueber die Weboberflaeche nicht anmelden
$cfg['Servers'][1]['AllowRoot'] = false;
$cfg['Servers'][1]['AllowNoPassword'] = false;
$cfg['VersionCheck'] = false;
$cfg['PmaNoRelation_DisableWarning'] = true;
// Nach 30 Minuten ohne Aktivitaet abmelden
$cfg['LoginCookieValidity'] = 1800;
