--!strict
-- Auth: @bytenand (Roblox) @y29r (Github)
-- Date: December 2nd, 2025
-- Deps: []

const HttpService: HttpService = game:GetService("HttpService")

const Connection = {}
Connection.__index = Connection
Connection.__type = "Connection"

export type Listener<T...> = (T...) -> ...any

export type ConnectionInternal<T...> = {
	__listeners: { [Listener<T...>]: boolean },
	Connected: boolean,
}

export type Connection<T...> = typeof(
	setmetatable({} :: ConnectionInternal<T...>, Connection)
)

function Connection.new<T...>() : Connection<T...>
	return setmetatable({
		__listeners = {},
		Connected = true,
	}, Connection)
end

--[[
	
	Connection:_addListener(listener: () -> nil) : Connection
	
	Adds a listener to when the connection will disconnect. Typically
	this is only used internally and shouldn't be used outside this
	scope.
	
]]
function Connection.__addListener<T...>(self: Connection<T...>, listener: Listener<T...>) : ()
	self.__listeners[listener] = true
end

--[[
	
	Connection:Disconnect() : nil
	
	"Disconnects" the Connection. In other words, iterates through all the
	listeners and runs them within another thread. Typically the listeners
	only exist to know when to disconnect an actual RBXScriptSignal.
	
	Will also set the Connected property of the Connection to false to
	tackle certain edge cases.
	
]]
function Connection.Disconnect<T...>(self: Connection<T...>) : ()
	for listener: Listener<T...> in self.__listeners do
		coroutine.resume(coroutine.create(listener))
	end
	
	self.Connected = false
end

const Signal = {}
Signal.__index = Signal
Signal.__type = "Signal"

export type SignalInternal<T...> = {
	__activeListeners: { [Listener<T...>]: boolean },
	__activeConnections: { [Connection<T...>]: boolean },
	__onceListeners: { [Listener<T...>]: boolean },
	__onceConnections: { [Connection<T...>]: boolean },
	__waitingListeners: { [Listener<T...> | string]: thread },
	isActive: boolean,
}

export type Signal<T...> = typeof(
	setmetatable({} :: SignalInternal<T...>, Signal)
)

function Signal.new<T...>() : Signal<T...>
	return setmetatable({
		__activeListeners = {},
		__activeConnections = {},
		__onceListeners = {},
		__onceConnections = {},
		__waitingListeners = {},
		isActive = true,
	}, Signal)
end

const function callListenersOfTable<T...>(listenerHash: {[Listener<T...>]: any}, ...: any) : ()
	for listener: Listener<T...> in listenerHash do
		task.spawn(listener, ...)
	end
end

const function disconnectAllConnections<T...>(connectionHash: { [Connection<T...>]: boolean }) : ()
	for connection: Connection<T...> in pairs(connectionHash) do
		if not connection.Connected then
			continue
		end
		
		connection:Disconnect()
	end
end

--[[
	
	Signal:__resumeThreads(...:any) : nil
	
	An internal method used to resume any paused threads which may
	have occured from the :Wait method.
	
	This shouldn't be ran outside this module as things may work
	in an unexpected manner.
	
]]

function Signal.__resumeThreads<T>(self: Signal<T>, ...: T) : ()
	for listener: Listener<...T> | string, thread: thread in self.__waitingListeners do
		if type(listener) == "function" then
			task.spawn(listener, ...)
		end
		
		const success: boolean, errorMessage: string = coroutine.resume(thread)
		if not success then
			const threadName: string = tostring(thread)
			
			warn(string.format("Failed to resume thread. Error message: %* | %*", errorMessage, threadName))
		end
	end
	
	table.clear(self.__waitingListeners)
end

--[[
	
	Signal:Fire(...) : nil
	
	Fires the Signal and passes any arguments passed to the listener Connections.
	If the Signal isn't active (due to being destroyed) and the method is called
	an error will be thrown.
	
	```lua
	const signal = Signal.new()
	
	signal:Connect(function(first, second)
		print(first, second) -> "Hello,", " world!"
	end)
	
	signal:Fire("Hello,", " world!")
	```
	
]]
function Signal.Fire<T>(self: Signal<T>, ...: T) : Signal<T>
	if not self.isActive then
		error("Attempted to fire a signal that is no longer active.")
	end
	
	callListenersOfTable(self.__activeListeners, ...)
	callListenersOfTable(self.__onceListeners, ...)
	
	table.clear(self.__onceListeners)
	
	disconnectAllConnections(self.__onceConnections)
	
	table.clear(self.__onceConnections)
	
	self:__resumeThreads(...)
	
	return self
end

--[[
	
	Signal:FireDefer(...) : nil
	
	Fires the Signal and passes any arguments passed to the listener Connections.
	If the Signal isn't active (due to being destroyed) and the method is called
	an error will be thrown.
	
	```lua
	const signal = Signal.new()
	
	signal:Connect(function(first, second)
		print(first, second) -> "Hello,", " world!"
	end)
	
	signal:FireDefer("Hello,", " world!")
	```
	
]]
function Signal.FireDefer<T>(self: Signal<T>, ...: T) : Signal<T>
	if not self.isActive then
		error("Attempted to fire a signal that is no longer active.")
	end
	
	const packArgs: { T } = { ... }
	
	task.defer(function()
		callListenersOfTable(self.__activeListeners, unpack(packArgs))
		callListenersOfTable(self.__onceListeners, unpack(packArgs))
		
		table.clear(self.__onceListeners)
		
		disconnectAllConnections(self.__onceConnections)
		
		table.clear(self.__onceConnections)
		
		self:__resumeThreads(unpack(packArgs))
	end)
	
	return self
end

--[[
	
	Signal:Connect(listener: (...any) -> nil) : Connection
	
	Creates a Connection for the Signal and the listener function passed
	in will listen for when the Signal has been fired.
	
	A Connection will be returned which can be disconnected. Upon the
	Connection being disconnected, the listener will be removed from
	the Signal's listeners table.
	
	```lua
	const signal = Signal.new()
	
	const connection = signal:Connect(function(something)
		print(something)
	end)
	
	signal:Fire("Something")
	
	``` -> "Something"
	
	```lua
	const signal = Signal.new()
	
	const connection = signal:Connect(function(something)
		print(something)
	end)
	
	-- disconnect the connection removing it from the Signal
	connection:Disconnect()
	
	signal:Fire("Something")
	
	``` -> nil (because the Connection was disconnected before the Signal was fired)
	
]]
function Signal.Connect<T...>(self: Signal<T...>, listener: Listener<T...>) : Connection<T...>
	assert(type(listener) == "function", "Signal:Connect listener argument must be a function type")
	assert(self.isActive, "Attempted to connect to a Signal that is inactive.")
	
	const activeListeners: { [Listener<T...>]: boolean } = self.__activeListeners
	const activeConnections: { [Connection<T...>]: boolean } = self.__activeConnections
	
	activeListeners[listener] = true
	
	const connection: Connection<T...> = Connection.new()
	
	connection:__addListener(function(...: T...)
		activeListeners[listener] = nil
		activeConnections[connection] = nil
	end)
	
	activeConnections[connection] = true
	
	return connection
end

--[[
	
	Signal:Once(listener: (...any) -> nil) : Connection
	
	Does the exact same thing as Signal:Connect, however it
	will only listen for the Signal to fire once, and once
	it does, it will self disconnect itself.
	
	```lua
	const signal = Signal.new()
	
	const connection = signal:Once(function(something)
		print(something)
	end)
	
	signal:Fire("Something1")
	signal:Fire("Something2")
	signal:Fire("Something3")
	
	``` -> "Something1" (Only "Something1" is printed because the connection disconnected itself after the first fire)
	
	```lua
	const signal = Signal.new()
	
	const connection = signal:Once(function(something)
		print(something)
	end)
	
	-- Disconnect the connection
	connection:Disconnect()
	
	signal:Fire("Something1")
	signal:Fire("Something2")
	signal:Fire("Something3")
	
	``` -> nil (Since the Connection was disconnected before any fire methods were called)
	
]]
function Signal.Once<T...>(self: Signal<T...>, listener: Listener<T...>) : Connection<T...>
	assert(type(listener) == "function", "Signal:Once listener argument must be a function type")
	assert(self.isActive, "Attempted to connect once to a Signal that is inactive.")
	
	const onceListeners: { [Listener<T...>]: boolean } = self.__onceListeners
	const onceConnections: { [Connection<T...>]: boolean } = self.__onceConnections
	
	onceListeners[listener] = true
	
	const connection: Connection<T...> = Connection.new()
	
	connection:__addListener(function(...: T...)
		onceListeners[listener] = nil
		onceConnections[connection] = nil
	end)
	
	onceConnections[connection] = true
	
	return connection
end

--[[
	
	Signal:Wait(listener: (...any) -> nil) : nil
	
	Acquires the current thread, stores it within the waiting listeners
	table and yields the current thread. The only way for the current
	thread to unyield is via :Fire.
	
]]
function Signal.Wait<T...>(self: Signal<T...>, listener: Listener<T...>?) : ...any
	const currentThread: thread = coroutine.running()
	
	if listener then
		self.__waitingListeners[listener] = currentThread
	else
		self.__waitingListeners[HttpService:GenerateGUID(false) :: any] = currentThread
	end
	
	return coroutine.yield()
end

--[[
	
	Signal:IsActive() : boolean
	
	Returns whether the Signal is active or not
	
]]
function Signal.IsActive<T...>(self: Signal<T...>) : boolean
	return self.isActive
end

--[[
	
	Signal:DisconnectAll() : nil
	
	Disconnects any connections attached to the Signal. "Once" connections
	take priority over standard connections.
	
]]
function Signal.DisconnectAll<T...>(self: Signal<T...>) : ()
	disconnectAllConnections(self.__onceConnections)
	disconnectAllConnections(self.__activeConnections)
end

--[[
	
	Signal:Destroy(shouldResumeThreads: boolean?) : nil
	
	Destroys the Signal and removes any listeners. Takes in a
	shouldRemoveThreads argument which determines whether the
	threads should be resumed before the Signal is completely destroyed.
	
]]
function Signal.Destroy<T>(self: Signal<T>, shouldResumeThreads: boolean?, ...: T) : ()
	shouldResumeThreads = shouldResumeThreads == nil
		and true
		or shouldResumeThreads
	
	table.clear(self.__activeListeners)
	table.clear(self.__onceListeners)
	table.clear(self.__onceConnections)
	
	self.isActive = false
	
	if shouldResumeThreads then
		self:__resumeThreads(...)
	end
end

return Signal