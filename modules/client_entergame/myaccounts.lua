-- My Accounts: lista das contas salvas, ao lado da janela Enter Game.
-- Uma lista por servidor (host + porta do login). Clique preenche conta e senha; duplo clique entra.
-- Conta e senha ficam no config.otml criptografadas com g_crypt (chave da máquina), como o "Remember".

MyAccounts = {}

local SETTINGS_KEY = 'MyAccounts'
local MIGRATED_KEY = 'MyAccountsMigrated'
local GAP = 2

local window
local accountList
local entries = {} -- { server, account (cifrada), password (cifrada), order }

local function enterGameWindow()
    return EnterGame and EnterGame.getWindow and EnterGame.getWindow()
end

local function serverKeyFor(host, port)
    return string.format('%s|%s', host or '', tostring(port or ''))
end

local function currentServerKey()
    local eg = enterGameWindow()
    if not eg then
        return serverKeyFor('', '')
    end
    return serverKeyFor(eg:getChildById('serverHostTextEdit'):getText(), eg:getChildById('serverPortTextEdit'):getText())
end

local function load()
    entries = {}
    local node = g_settings.getNode(SETTINGS_KEY) or {}
    for _, entry in pairs(node) do
        if type(entry) == 'table' and entry.server and entry.account then
            table.insert(entries, {
                server = entry.server,
                account = entry.account,
                password = entry.password or '',
                order = tonumber(entry.order) or 0
            })
        end
    end
    table.sort(entries, function(a, b) return a.order < b.order end)
end

local function save()
    local node = {}
    for i, entry in ipairs(entries) do
        entry.order = i
        node['a' .. i] = entry
    end
    if #entries > 0 then
        g_settings.setNode(SETTINGS_KEY, node)
    else
        g_settings.remove(SETTINGS_KEY)
    end
    g_configs.saveSettings()
end

local function findEntry(server, account)
    for i, entry in ipairs(entries) do
        if entry.server == server and safeDecrypt(entry.account) == account then
            return i, entry
        end
    end
end

local function addOrUpdate(server, account, password)
    if not account or account == '' then
        return false
    end
    local _, entry = findEntry(server, account)
    if entry then
        entry.password = g_crypt.encrypt(password or '')
    else
        table.insert(entries, {
            server = server,
            account = g_crypt.encrypt(account),
            password = g_crypt.encrypt(password or ''),
            order = #entries + 1
        })
    end
    return true
end

-- Contas que já estavam salvas pelo "Remember" (uma por host) entram na lista uma única vez.
local function migrate()
    if g_settings.getBoolean(MIGRATED_KEY) then
        return
    end
    local servers = g_settings.getNode('ServerList') or {}
    for host, data in pairs(servers) do
        if type(data) == 'table' then
            local account = safeDecrypt(data.account)
            if #account > 0 then
                addOrUpdate(serverKeyFor(host, data.port), account, safeDecrypt(data.password))
            end
        end
    end
    g_settings.set(MIGRATED_KEY, true)
    save()
end

local function placeWindow()
    local eg = enterGameWindow()
    if not window or not eg then
        return
    end
    window:setHeight(eg:getHeight())
    local x = eg:getX() + eg:getWidth() + GAP
    if x + window:getWidth() > rootWidget:getWidth() then
        x = eg:getX() - window:getWidth() - GAP
    end
    window:setPosition({ x = x, y = eg:getY() })
end

local function fillFields(entry)
    local eg = enterGameWindow()
    if not eg or not entry then
        return
    end
    EnterGame.setAccountName(entry.account)
    EnterGame.setPassword(entry.password)
end

function MyAccounts.refresh()
    if not accountList then
        return
    end
    accountList:destroyChildren()
    local server = currentServerKey()
    for _, entry in ipairs(entries) do
        if entry.server == server then
            local row = g_ui.createWidget('MyAccountRow', accountList)
            row:setText(safeDecrypt(entry.account))
            row.entry = entry
            row.onDoubleClick = function()
                fillFields(entry)
                EnterGame.doLogin()
                return true
            end
        end
    end
end

function MyAccounts.remember(account, password)
    if addOrUpdate(currentServerKey(), account, password) then
        save()
        MyAccounts.refresh()
    end
end

function MyAccounts.removeSelected()
    local row = accountList and accountList:getFocusedChild()
    if not row or not row.entry then
        return
    end
    local account = safeDecrypt(row.entry.account)
    local server = row.entry.server
    local index = findEntry(server, account)
    if index then
        table.remove(entries, index)
        save()
    end

    -- se era a conta que o "Remember" carrega ao abrir, ela também sai de lá
    local eg = enterGameWindow()
    if eg and ServerList then
        local host = eg:getChildById('serverHostTextEdit'):getText()
        local servers = g_settings.getNode('ServerList') or {}
        if servers[host] and safeDecrypt(servers[host].account) == account then
            ServerList.setServerAccount(host, '')
            ServerList.setServerPassword(host, '')
            ServerList.setServerAutologin(host, false)
            ServerList.save()
        end
    end
    if eg and eg:getChildById('accountNameTextEdit'):getText() == account then
        EnterGame.clearAccountFields()
    end
    MyAccounts.refresh()
end

local function onEnterGameGeometry()
    placeWindow()
end

local function onEnterGameVisibility(_, visible)
    if not window then
        return
    end
    if visible then
        MyAccounts.refresh()
        placeWindow()
        window:show()
        window:raise()
    else
        window:hide()
    end
end

local function onServerChange()
    MyAccounts.refresh()
end

function MyAccounts.init()
    local eg = enterGameWindow()
    if not eg then
        return
    end
    window = g_ui.displayUI('myaccounts')
    accountList = window:getChildById('accountList')
    connect(accountList, {
        onChildFocusChange = function(_, focused)
            if focused and focused.entry then
                fillFields(focused.entry)
            end
        end
    })

    load()
    migrate()

    -- a Enter Game continua centralizada, mas deslocada para o par (janela + lista) ficar no meio
    eg:setMarginRight(math.floor((window:getWidth() + GAP) / 2))

    connect(eg, {
        onGeometryChange = onEnterGameGeometry,
        onVisibilityChange = onEnterGameVisibility
    })
    connect(eg:getChildById('serverHostTextEdit'), { onTextChange = onServerChange })
    connect(eg:getChildById('serverPortTextEdit'), { onTextChange = onServerChange })

    MyAccounts.refresh()
    if eg:isVisible() then
        onEnterGameVisibility(eg, true)
    end
end

function MyAccounts.terminate()
    local eg = enterGameWindow()
    if eg then
        disconnect(eg, {
            onGeometryChange = onEnterGameGeometry,
            onVisibilityChange = onEnterGameVisibility
        })
        disconnect(eg:getChildById('serverHostTextEdit'), { onTextChange = onServerChange })
        disconnect(eg:getChildById('serverPortTextEdit'), { onTextChange = onServerChange })
    end
    if window then
        window:destroy()
        window = nil
    end
    accountList = nil
    entries = {}
    MyAccounts = nil
end
