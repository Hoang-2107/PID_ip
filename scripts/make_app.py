# Tao platform + ung dung pid_demo tu pid_soc.xsa roi build
import os, vitis
root = os.path.dirname(os.path.dirname(os.path.abspath(__file__))).replace("\\", "/")
ws = root + "/vitis_ws"
client = vitis.create_client()
client.set_workspace(path=ws)
plat = client.create_platform_component(name="pid_platform", hw_design=root + "/pid_soc.xsa",
    os="standalone", cpu="microblaze_0", domain_name="standalone_microblaze_0")
plat.build()
app = client.create_app_component(name="pid_demo",
    platform=ws + "/pid_platform/export/pid_platform/pid_platform.xpfm",
    domain="standalone_microblaze_0", template="empty_application")
app.import_files(from_loc=root + "/sw", files=["main.c"], dest_dir_in_cmp="src")
app.build()
vitis.dispose()
