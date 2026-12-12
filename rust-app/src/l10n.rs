//! Bilingual UI strings (Chinese / English).

use crate::hw::SensorName;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum Lang {
    Zh,
    En,
}

impl Lang {
    pub fn other(self) -> Self {
        match self {
            Lang::Zh => Lang::En,
            Lang::En => Lang::Zh,
        }
    }

    pub fn detect() -> Self {
        match sys_locale::get_locale() {
            Some(loc) if loc.to_lowercase().starts_with("zh") => Lang::Zh,
            _ => Lang::En,
        }
    }

    pub fn label(self) -> &'static str {
        match self {
            Lang::Zh => "中",
            Lang::En => "EN",
        }
    }
}

pub struct L10n(pub Lang);

impl L10n {
    pub fn app_title(&self) -> &'static str {
        match self.0 {
            Lang::Zh => "风扇控制",
            Lang::En => "Fan Control",
        }
    }

    pub fn section_fans(&self) -> &'static str {
        match self.0 {
            Lang::Zh => "风扇",
            Lang::En => "Fans",
        }
    }

    pub fn section_temperature(&self) -> &'static str {
        match self.0 {
            Lang::Zh => "温度",
            Lang::En => "Temperature",
        }
    }

    pub fn stat_cpu(&self) -> &'static str {
        match self.0 {
            Lang::Zh => "处理器",
            Lang::En => "CPU",
        }
    }

    pub fn stat_memory(&self) -> &'static str {
        match self.0 {
            Lang::Zh => "内存",
            Lang::En => "Memory",
        }
    }

    pub fn stat_max_temp(&self) -> &'static str {
        match self.0 {
            Lang::Zh => "峰值温度",
            Lang::En => "Peak temp",
        }
    }

    pub fn mode_system(&self) -> &'static str {
        match self.0 {
            Lang::Zh => "系统",
            Lang::En => "Auto",
        }
    }

    pub fn mode_performance(&self) -> &'static str {
        match self.0 {
            Lang::Zh => "性能",
            Lang::En => "Boost",
        }
    }

    pub fn mode_manual(&self) -> &'static str {
        match self.0 {
            Lang::Zh => "手动",
            Lang::En => "Manual",
        }
    }

    pub fn connected(&self) -> &'static str {
        match self.0 {
            Lang::Zh => "SMC 已连接",
            Lang::En => "SMC connected",
        }
    }

    pub fn disconnected(&self) -> &'static str {
        match self.0 {
            Lang::Zh => "SMC 未连接",
            Lang::En => "SMC offline",
        }
    }

    pub fn refresh_hint(&self) -> &'static str {
        match self.0 {
            Lang::Zh => "每 1 秒刷新",
            Lang::En => "refreshing every second",
        }
    }

    pub fn sim_badge(&self) -> &'static str {
        match self.0 {
            Lang::Zh => "模拟数据",
            Lang::En => "Simulated",
        }
    }

    pub fn manual_hint(&self) -> &'static str {
        match self.0 {
            Lang::Zh => "松开滑块后写入转速",
            Lang::En => "Speed is applied on release",
        }
    }

    pub fn launch_at_login(&self) -> &'static str {
        match self.0 {
            Lang::Zh => "开机自启动",
            Lang::En => "Launch at login",
        }
    }

    pub fn fan_fallback_name(&self, id: usize) -> String {
        match self.0 {
            Lang::Zh => format!("风扇 {}", id + 1),
            Lang::En => format!("Fan {}", id + 1),
        }
    }

    pub fn rpm_range(&self) -> &'static str {
        match self.0 {
            Lang::Zh => "转速范围",
            Lang::En => "Range",
        }
    }

    pub fn fan_stopped(&self) -> &'static str {
        match self.0 {
            Lang::Zh => "已停转",
            Lang::En => "Stopped",
        }
    }

    pub fn fan_passive(&self) -> &'static str {
        match self.0 {
            Lang::Zh => "被动散热",
            Lang::En => "Passive cooling",
        }
    }

    pub fn sensor_name(&self, name: SensorName) -> &'static str {
        use SensorName as S;
        match (self.0, name) {
            (Lang::Zh, S::Ambient) => "环境",
            (Lang::En, S::Ambient) => "Ambient",
            (Lang::Zh, S::Ambient2) => "环境 2",
            (Lang::En, S::Ambient2) => "Ambient 2",
            (Lang::Zh, S::CpuProximity) => "CPU 近接",
            (Lang::En, S::CpuProximity) => "CPU Proximity",
            (Lang::Zh, S::CpuCore1) => "CPU 核心",
            (Lang::En, S::CpuCore1) => "CPU Core",
            (Lang::Zh, S::CpuCore) => "CPU 核心",
            (Lang::En, S::CpuCore) => "CPU Core",
            (Lang::Zh, S::CpuCore2) => "CPU 核心 2",
            (Lang::En, S::CpuCore2) => "CPU Core 2",
            (Lang::Zh, S::CpuCore3) => "CPU 核心 3",
            (Lang::En, S::CpuCore3) => "CPU Core 3",
            (Lang::Zh, S::CpuCore4) => "CPU 核心 4",
            (Lang::En, S::CpuCore4) => "CPU Core 4",
            (Lang::Zh, S::CpuCore5) => "CPU 核心 5",
            (Lang::En, S::CpuCore5) => "CPU Core 5",
            (Lang::Zh, S::CpuCore6) => "CPU 核心 6",
            (Lang::En, S::CpuCore6) => "CPU Core 6",
            (Lang::Zh, S::CpuCore7) => "CPU 核心 7",
            (Lang::En, S::CpuCore7) => "CPU Core 7",
            (Lang::Zh, S::CpuCore8) => "CPU 核心 8",
            (Lang::En, S::CpuCore8) => "CPU Core 8",
            (Lang::Zh, S::CpuCore9) => "CPU 核心 9",
            (Lang::En, S::CpuCore9) => "CPU Core 9",
            (Lang::Zh, S::GpuProximity) => "GPU 近接",
            (Lang::En, S::GpuProximity) => "GPU Proximity",
            (Lang::Zh, S::GpuCore) => "GPU 核心",
            (Lang::En, S::GpuCore) => "GPU Core",
            (Lang::Zh, S::GpuCore2) => "GPU 核心 2",
            (Lang::En, S::GpuCore2) => "GPU Core 2",
            (Lang::Zh, S::GpuProximity2) => "GPU 近接 2",
            (Lang::En, S::GpuProximity2) => "GPU Proximity 2",
            (Lang::Zh, S::MemoryProximity) => "内存近接",
            (Lang::En, S::MemoryProximity) => "Memory Proximity",
            (Lang::Zh, S::MemorySlot1) => "内存插槽 1",
            (Lang::En, S::MemorySlot1) => "Memory Slot 1",
            (Lang::Zh, S::MemorySlot2) => "内存插槽 2",
            (Lang::En, S::MemorySlot2) => "Memory Slot 2",
            (Lang::Zh, S::MemorySlot3) => "内存插槽 3",
            (Lang::En, S::MemorySlot3) => "Memory Slot 3",
            (Lang::Zh, S::MemorySlot4) => "内存插槽 4",
            (Lang::En, S::MemorySlot4) => "Memory Slot 4",
            (Lang::Zh, S::NorthbridgeProximity) => "北桥近接",
            (Lang::En, S::NorthbridgeProximity) => "Northbridge Proximity",
            (Lang::Zh, S::Northbridge2) => "北桥 2",
            (Lang::En, S::Northbridge2) => "Northbridge 2",
            (Lang::Zh, S::NorthbridgeCore) => "北桥核心",
            (Lang::En, S::NorthbridgeCore) => "Northbridge Core",
            (Lang::Zh, S::Heatpipe1) => "热管 1",
            (Lang::En, S::Heatpipe1) => "Heatpipe 1",
            (Lang::Zh, S::Heatpipe2) => "热管 2",
            (Lang::En, S::Heatpipe2) => "Heatpipe 2",
            (Lang::Zh, S::Heatpipe3) => "热管 3",
            (Lang::En, S::Heatpipe3) => "Heatpipe 3",
            (Lang::Zh, S::Palmrest) => "掌托",
            (Lang::En, S::Palmrest) => "Palmrest",
            (Lang::Zh, S::Palmrest2) => "掌托 2",
            (Lang::En, S::Palmrest2) => "Palmrest 2",
            (Lang::Zh, S::Battery) => "电池 1",
            (Lang::En, S::Battery) => "Battery 1",
            (Lang::Zh, S::Battery2) => "电池 2",
            (Lang::En, S::Battery2) => "Battery 2",
            (Lang::Zh, S::Battery3) => "电池 3",
            (Lang::En, S::Battery3) => "Battery 3",
            (Lang::Zh, S::Airport) => "无线模块",
            (Lang::En, S::Airport) => "Airport",
            (Lang::Zh, S::Power) => "电源",
            (Lang::En, S::Power) => "Power",
            (Lang::Zh, S::Power2) => "电源 2",
            (Lang::En, S::Power2) => "Power 2",
            (Lang::Zh, S::Odd) => "光驱",
            (Lang::En, S::Odd) => "Optical Drive",
            (Lang::Zh, S::Display) => "显示器 1",
            (Lang::En, S::Display) => "Display 1",
            (Lang::Zh, S::Display2) => "显示器 2",
            (Lang::En, S::Display2) => "Display 2",
            (Lang::Zh, S::HddBay1) => "硬盘位 1",
            (Lang::En, S::HddBay1) => "HDD Bay 1",
            (Lang::Zh, S::HddBay2) => "硬盘位 2",
            (Lang::En, S::HddBay2) => "HDD Bay 2",
            (Lang::Zh, S::HddBay3) => "硬盘位 3",
            (Lang::En, S::HddBay3) => "HDD Bay 3",
            (Lang::Zh, S::HddBay4) => "硬盘位 4",
            (Lang::En, S::HddBay4) => "HDD Bay 4",
            (Lang::Zh, S::SystemPower) => "系统功耗",
            (Lang::En, S::SystemPower) => "System Power",
        }
    }
}
