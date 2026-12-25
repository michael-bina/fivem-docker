-- entrypoint.sh schreibt bei "docker stop" 1 in die Datei stop.flag.
-- QBCore speichert Spieler beim Verlassen, deshalb werden alle abgemeldet.
-- Danach meldet eine 2, dass der Prozess beendet werden darf.
local name = GetCurrentResourceName()

CreateThread(function()
    while LoadResourceFile(name, 'stop.flag') ~= '1' do
        Wait(1000)
    end
    local players = GetPlayers()
    print(('Server stoppt, %d Spieler werden gespeichert ...'):format(#players))
    for _, id in ipairs(players) do
        DropPlayer(id, 'Der Server wird neu gestartet. Bitte gleich wieder verbinden.')
    end
    if #players > 0 then Wait(5000) end
    SaveResourceFile(name, 'stop.flag', '2', -1)
end)
