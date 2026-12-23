module("luci.controller.netbird", package.seeall)

function index()
	if not nixio.fs.access("/etc/config/netbird") then
		return
	end

	entry({"admin", "services", "netbird"}, view("netbird"), _("NetBird"), 60).dependent = true
end
