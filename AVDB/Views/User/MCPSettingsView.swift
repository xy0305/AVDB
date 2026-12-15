//
//  MCPSettingsView.swift
//  AVDB
//
//  Build 361: MCP 服务器设置页。默认关闭，手动开启；仅 App 前台运行，
//  局域网内外部 AI 客户端带 Bearer 令牌连接。只读工具，不暴露写操作。
//

import SwiftUI
import UIKit

struct MCPSettingsView: View {
    @ObservedObject private var server = MCPServerStore.shared
    @State private var enabled = MCPSettings.isEnabled
    @State private var portText = String(MCPSettings.port)
    @State private var token = MCPSettings.accessToken()
    @State private var copiedHint: String?

    var body: some View {
        List {
            Section {
                Toggle("启用 MCP 服务器", isOn: $enabled)
                    .accessibilityIdentifier("mcp-enabled-toggle")
                    .onChange(of: enabled) { _, on in
                        MCPSettings.isEnabled = on
                        if on {
                            token = MCPSettings.accessToken()
                            server.start()
                        } else {
                            server.stop()
                        }
                    }
                HStack {
                    Text("状态")
                    Spacer()
                    Text(server.statusText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.trailing)
                }
                if let last = server.lastRequestAt {
                    HStack {
                        Text("最近请求")
                        Spacer()
                        Text("\(server.requestCount) 次 · \(last.formatted(date: .omitted, time: .standard))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } footer: {
                Text("默认关闭。开启后仅在 AVDB 位于前台时运行，进后台自动停止、回前台自动恢复。同一局域网内的 AI 客户端可连接，只读：搜索、详情、收藏、最新、排行；不提供任何写操作，磁链只返回数量。")
            }

            Section("连接信息") {
                copyRow(title: "地址", value: server.endpointDescription)
                copyRow(title: "令牌", value: token)
                Button("重置令牌", role: .destructive) {
                    token = MCPSettings.resetToken()
                    copiedHint = "令牌已重置，旧令牌立即失效"
                }
                HStack {
                    Text("端口")
                    Spacer()
                    TextField("8765", text: $portText)
                        .keyboardType(.numberPad)
                        .multilineTextAlignment(.trailing)
                        .frame(width: 90)
                    Button("应用") {
                        if let port = Int(portText), (1024...65535).contains(port) {
                            MCPSettings.port = port
                            server.restartForPortChange()
                            copiedHint = "端口已更新"
                        } else {
                            copiedHint = "端口须在 1024–65535 之间"
                        }
                    }
                }
                if let copiedHint {
                    Text(copiedHint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Section("客户端配置示例") {
                Text("""
                {
                  "mcpServers": {
                    "avdb": {
                      "url": "\(server.endpointDescription)",
                      "headers": {
                        "Authorization": "Bearer \(token)"
                      }
                    }
                  }
                }
                """)
                .font(.caption.monospaced())
                .textSelection(.enabled)
            }
        }
        .navigationTitle("MCP 服务器")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            enabled = MCPSettings.isEnabled
            portText = String(MCPSettings.port)
            token = MCPSettings.accessToken()
            if enabled { server.start() }
        }
    }

    private func copyRow(title: String, value: String) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(value)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
            Spacer()
            Button {
                UIPasteboard.general.string = value
                copiedHint = "\(title)已复制"
            } label: {
                Image(systemName: "doc.on.doc")
            }
            .buttonStyle(.plain)
            .accessibilityLabel("复制\(title)")
        }
    }
}
