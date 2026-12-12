import json
import subprocess
import sys
from pathlib import Path

# getting the list of servers
try:
    # Get the exact folder where this script lives
    script_folder = Path(__file__).resolve().parent
    json_full_path = script_folder / "inventory.json"
    with open(json_full_path, "r", encoding="utf-8") as json_file:
        servers_list = json.load(json_file)

except FileNotFoundError:
    print("File not found. Please check the file path.")
    sys.exit(1)

except json.JSONDecodeError:
    print("ERROR: Invalid JSON syntax in inventory file.")
    sys.exit(1)

#servers_final_list = []

# def function for getting the usage level of all 3 components
def get_alert_level(usage, warning, critical):

    if usage < warning:
        return "OK"
    elif usage < critical:
        return "WARNING"
    else:
        return "CRITICAL"

# setting an empty list for future servers data
results = []

for item in servers_list:

    # setting an empty dictionary which will include each servers data
    server_dict = {}

    try:

        # finding the vms state
        res = subprocess.run(
            ["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=2", f"{item['username']}@{item['ip_address']}", "uptime"],
            capture_output=True,
            timeout=5,
            text=True
        )

        if res.returncode == 0:
            server_state = "Running"
        elif any(msg in res.stderr for msg in ("timed out", "No route to host", "Connection refused")):
            server_state = "UNREACHABLE"
        else:
            server_state = "UNKNOWN"

    except subprocess.TimeoutExpired:
        server_state = "UNREACHABLE"

    if server_state == "Running":

        # getting memory usage
        try:
            memory = subprocess.run(
                ["ssh", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=accept-new", f"{item['username']}@{item['ip_address']}",
        "free", "-b"],
                capture_output=True,
                timeout=5,
                text=True,
                check=True
            )
            memory_output = memory.stdout.splitlines()[1].split()
            total = int(memory_output[1])
            available = int(memory_output[6])
            mem_usage_percent = (total - available) / total * 100

        except (subprocess.TimeoutExpired, subprocess.CalledProcessError, IndexError, ValueError, ZeroDivisionError):
            mem_usage_percent = "ERROR"

        # getting disk usage
        try:
            disk = subprocess.run(
                ["ssh", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=accept-new",
                f"{item['username']}@{item['ip_address']}", "df", "-Ph", "/"],
                capture_output=True,
                timeout=5,
                text=True,
                check=True
            )
            disk_output = disk.stdout.splitlines()[1].split()
            disk_usage_percent = float(disk_output[4].split("%")[0])

        except (subprocess.TimeoutExpired, subprocess.CalledProcessError, IndexError, ValueError):
            disk_usage_percent = "ERROR"

        # getting cpu usage
        try:
            cpu = subprocess.run(
                ["ssh", "-o", "BatchMode=yes", "-o", "StrictHostKeyChecking=accept-new",
                "-o", "ConnectTimeout=2", f"{item['username']}@{item['ip_address']}",
                'top -bn2 -d 1 | grep "Cpu(s)" | tail -1'],
                capture_output=True,
                timeout=5,
                text=True,
                check=True
            )
            cpu_output = cpu.stdout.split(",")

            # taking the list of items and creating a new list with items that have the string id
            cpu_idle = list(filter(lambda item: 'id' in item, cpu_output))[0]
            cpu_idle_num = float(cpu_idle.replace(" ", "").replace("id", ""))
            cpu_usage_percent = 100 - cpu_idle_num

        except (subprocess.TimeoutExpired, subprocess.CalledProcessError, IndexError, ValueError):
            cpu_usage_percent = "ERROR"

        # creating for each server a dictionary of all monitoring results
        server_dict["name"] = item["name"]
        server_dict["state"] = server_state
        server_dict["disk"] = disk_usage_percent
        server_dict["memory"] = mem_usage_percent
        server_dict["cpu"] = cpu_usage_percent
        server_dict["ip"] = item["ip_address"]

        # appending the servers data to a list of all servers
        results.append(server_dict)

    else:
        server_dict["name"] = item["name"]
        server_dict["state"] = server_state
        results.append(server_dict)

# printing the results
for server_result in results:
    name = server_result['name']
    state = server_result['state']

    if state == "Running":
        ip_msg = f"IP: {server_result['ip']}"

        # set cpu message var
        if server_result['cpu'] == "ERROR":
            cpu_msg = f"CPU: {server_result['cpu']}"
        else:
            cpu_msg = f"CPU: {server_result['cpu']:.2f}% - {get_alert_level(server_result['cpu'], 80, 95)}"

        # set memory message var
        if server_result['memory'] == "ERROR":
            mem_msg = f"Memory: {server_result['memory']}"
        else:
            mem_msg = f"Memory: {server_result['memory']:.2f}% - {get_alert_level(server_result['memory'], 75, 90)}"

        # set disk message var
        if server_result['disk'] == "ERROR":
            disk_msg = f"Disk: {server_result['disk']}"
        else:
            disk_msg = f"Disk: {server_result['disk']:.0f}% - {get_alert_level(server_result['disk'], 70, 85)}"

        print(f"{name} - {state}\n{ip_msg}\n{cpu_msg}\n{mem_msg}\n{disk_msg}\n")

    else:
        print(f"{name} - {state}\n")
